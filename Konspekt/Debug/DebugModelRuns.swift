#if DEBUG
import Darwin
import Foundation
import MLXLMCommon
import UIKit

@MainActor
enum DebugModelRuns {
    private static let benchmarkTokenLimit = 128

    static func scanBenchmark(prefix: String) async {
        guard !prefix.isEmpty,
              let model = LocalModel.available.first(where: { $0.id == "mlx-community/Qwen3.5-2B-4bit" }) else {
            print("KONSPEKT_SCAN_FAILED missing-prefix-or-model")
            return
        }
        let root = URL.documentsDirectory.appendingPathComponent("AutoTileBenchmark")
        let clock = ProcessInfo.processInfo
        let runtime = MLXLocalModelRuntime()
        let restoreIdleTimer = disableIdleTimer()
        defer { restoreIdleTimer() }
        do {
            let files = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
                .filter { $0.pathExtension == "png" && $0.lastPathComponent.hasPrefix(prefix) }
                .sorted { $0.lastPathComponent < $1.lastPathComponent }
            guard !files.isEmpty else {
                print("KONSPEKT_SCAN_FAILED no-images")
                return
            }
            let loadStart = clock.systemUptime
            try await runtime.loadVision(model)
            print("KONSPEKT_SCAN_LOADED seconds=\(clock.systemUptime - loadStart) count=\(files.count)")
            for url in files {
                try Task.checkCancellation()
                try await GPUDutyCycle.waitUntilCool()
                let name = url.deletingPathExtension().lastPathComponent
                let thermalBefore = clock.thermalState.rawValue
                let start = clock.systemUptime
                let imageData = try Data(contentsOf: url)
                let text = (try? await TextRecognizer.recognize(imageData, languageCorrection: false)) ?? ""
                try Task.checkCancellation()
                let image = UIImage(data: imageData)?.cgImage
                let pixels = (image?.width ?? 0) * (image?.height ?? 0)
                let limit = ScanBudget.limit(text: text, pixels: pixels)
                let scan = ScanGeneration()
                let prepared = clock.systemUptime
                let prompt = """
                    Дословно перепиши всю рукопись на изображении сверху вниз.
                    Сохраняй строки, числа, знаки, дроби, степени и индексы формул. Формулы можно записать в LaTeX.
                    Неразборчивое обозначь [неразборчиво]. Не исправляй и не дополняй оригинал.
                    Выведи только транскрипцию.
                    """
                var firstText: Double?
                var answer = ""
                var info: GenerateCompletionInfo?
                let duty = try await runtime.generate(
                    for: prompt, images: [.url(url)],
                    imagePixelBudget: 1_003_520, maxTokens: limit, temperature: 0, transformer: scan
                ) { event in
                    switch event {
                    case .chunk(let text) where !text.isEmpty:
                        if firstText == nil { firstText = clock.systemUptime - start }
                        answer += text
                    case .info(let completion): info = completion
                    default: break
                    }
                }
                let elapsed = clock.systemUptime - start
                let memory = benchmarkMemory()
                let period = scan.period.withLock { $0 }
                let row: [String: Any] = [
                    "limit": limit, "loop_period": period, "vision_s": prepared - start,
                    "page": name, "answer": answer,
                    "total_s": elapsed, "first_s": firstText ?? -1,
                    "input_tokens": info?.promptTokenCount ?? -1, "output_tokens": info?.generationTokenCount ?? -1,
                    "stop": period > 0 ? "loop" : (info.map { String(describing: $0.stopReason) } ?? "unknown"), "current_mib": memory.current,
                    "process_peak_mib": memory.peak, "thermal_before": thermalBefore,
                    "thermal_after": clock.thermalState.rawValue, "pause_s": duty.pausedSeconds
                ]
                let data = try JSONSerialization.data(withJSONObject: row, options: [.sortedKeys])
                print("KONSPEKT_SCAN_RESULT " + String(decoding: data, as: UTF8.self))
                fflush(stdout)
            }
            print("KONSPEKT_SCAN_DONE")
        } catch {
            print("KONSPEKT_SCAN_FAILED error=\(String(reflecting: error))")
        }
        fflush(stdout)
    }

    static func prompt(_ model: LocalModel, prompt: String, maxTokens: Int) async {
        let runtime = MLXLocalModelRuntime()
        let clock = ProcessInfo.processInfo
        let restoreIdleTimer = disableIdleTimer()
        defer { restoreIdleTimer() }
        do {
            try await runtime.load(model) { _ in }
            let thermalBefore = clock.thermalState.rawValue
            let start = clock.systemUptime
            let logThermal: @Sendable (String) -> Void = { event in
                let state = clock.thermalState
                let target = Int((GPUDutyCycle.Mode.adaptive.activeFraction(at: state) * 100).rounded())
                print("\nKONSPEKT_THERMAL event=\(event) elapsed_s=\(clock.systemUptime - start) state=\(state.rawValue) target_percent=\(target)")
                fflush(stdout)
            }
            let thermalObserver = NotificationCenter.default.addObserver(
                forName: ProcessInfo.thermalStateDidChangeNotification, object: nil, queue: .main
            ) { _ in
                logThermal("changed")
            }
            defer { NotificationCenter.default.removeObserver(thermalObserver) }
            var answer = ""
            var firstText: TimeInterval?
            var completion: GenerateCompletionInfo?
            print("KONSPEKT_PROMPT start model=\(model.id) mode=adaptive max_tokens=\(maxTokens) thermal_before=\(thermalBefore)")
            logThermal("start")
            let duty = try await runtime.generate(for: prompt, mode: .adaptive, maxTokens: maxTokens) { event in
                switch event {
                case let .chunk(text) where !text.isEmpty:
                    if firstText == nil { firstText = clock.systemUptime - start }
                    answer += text
                    print(text, terminator: "")
                    fflush(stdout)
                case let .info(info): completion = info
                default: break
                }
            }
            logThermal("end")
            print()
            guard let completion, let firstText else {
                print("KONSPEKT_PROMPT failed=no-response")
                return
            }
            let targets = duty.targetChanges.map(String.init).joined(separator: ",")
            print("KONSPEKT_PROMPT result input_tokens=\(completion.promptTokenCount) output_tokens=\(completion.generationTokenCount) stop=\(completion.stopReason) first_text_s=\(firstText) decode_tok_s=\(completion.tokensPerSecond) total_s=\(clock.systemUptime - start) target_percent=\(targets) pause_s=\(duty.pausedSeconds) pauses=\(duty.pauses) thermal_after=\(clock.thermalState.rawValue)")
            print("KONSPEKT_PROMPT answer=\(String(reflecting: answer))")
        } catch {
            print("KONSPEKT_PROMPT failed=\(error.localizedDescription)")
        }
    }

    static func benchmark(_ model: LocalModel, mode: GPUDutyCycle.Mode) async {
        let runtime = MLXLocalModelRuntime()
        let prompts = [
            "Напиши связное объяснение для студента. Почему несколько измерений одной величины дают разные результаты? Опиши причины разброса, приведи пример и объясни, как представить результат в отчёте. Напиши не меньше 170 слов.",
            String(repeating: "На лекции обсуждали погрешности измерения, проверку приборов и сравнение результатов. ", count: 100)
                + "По тексту перечисли темы лекции и составь подробный план повторения с примерами. Напиши не меньше 170 слов."
        ]
        let clock = ProcessInfo.processInfo
        let start = clock.systemUptime
        let baseline = benchmarkMemory()
        let restoreIdleTimer = disableIdleTimer()
        defer { restoreIdleTimer() }
        do {
            print("KONSPEKT_BENCH start model=\(model.id) mode=\(mode) os=\(UIDevice.current.systemVersion) baseline_mib=\(baseline.current)")
            try await runtime.load(model) { _ in }
            let loaded = benchmarkMemory()
            print("KONSPEKT_BENCH loaded prepare_s=\(clock.systemUptime - start) footprint_mib=\(loaded.current) peak_mib=\(loaded.peak)")
            for run in 0...6 {
                let scenario = run <= 3 ? 0 : 1
                let thermalBefore = clock.thermalState
                let turnStart = clock.systemUptime
                var firstText: Double?
                var completion: GenerateCompletionInfo?
                var answer = ""
                let duty = try await runtime.generate(
                    for: prompts[scenario], mode: mode, maxTokens: benchmarkTokenLimit,
                    instructions: "Отвечай кратко и по-русски."
                ) { event in
                    switch event {
                    case let .chunk(text) where !text.isEmpty:
                        if firstText == nil { firstText = clock.systemUptime - turnStart }
                        answer += text
                    case let .info(info): completion = info
                    default: break
                    }
                }
                guard let info = completion, let firstText else {
                    print("KONSPEKT_BENCH failed=no-response run=\(run)")
                    return
                }
                let total = clock.systemUptime - turnStart
                let memory = benchmarkMemory()
                print("KONSPEKT_BENCH run=\(run) scenario=\(scenario) first_text_s=\(firstText) engine_prompt_s=\(info.promptTime) prefill_tok_s=\(info.promptTokensPerSecond) decode_tok_s=\(info.tokensPerSecond) input_tokens=\(info.promptTokenCount) output_tokens=\(info.generationTokenCount) paced_work_s=\(duty.pacedWorkSeconds) gpu_pause_s=\(duty.pausedSeconds) gpu_pauses=\(duty.pauses) total_s=\(total) current_mib=\(memory.current) peak_mib=\(memory.peak) thermal_before=\(thermalBefore.rawValue) thermal_after=\(clock.thermalState.rawValue)")
                if run == 1 || run == 4 { print("KONSPEKT_BENCH sample=\(String(reflecting: answer))") }
            }
            print("KONSPEKT_BENCH done model=\(model.id)")
        } catch {
            print("KONSPEKT_BENCH failed=\(error.localizedDescription)")
        }
    }

    private static func benchmarkMemory() -> (current: Int, peak: Int) {
        var info = task_vm_info_data_t()
        let capacity = MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size
        var count = mach_msg_type_number_t(capacity)
        let status = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: capacity) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        guard status == KERN_SUCCESS else { return (-1, -1) }
        return (Int(info.phys_footprint / 1_048_576), Int(info.ledger_phys_footprint_peak / 1_048_576))
    }

    private static func disableIdleTimer() -> () -> Void {
        let previous = UIApplication.shared.isIdleTimerDisabled
        UIApplication.shared.isIdleTimerDisabled = true
        return { UIApplication.shared.isIdleTimerDisabled = previous }
    }
}
#endif
