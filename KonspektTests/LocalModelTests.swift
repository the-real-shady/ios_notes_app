import Darwin
import Foundation
import MLXLMCommon
import XCTest
@testable import Konspekt

@MainActor
final class LocalModelTests: XCTestCase {
    func testDraftRejectsPartialText() throws {
        var draft = ModelDraft()
        draft.receive(.chunk("Незаконченная формула"))
        XCTAssertThrowsError(try draft.finishedText())
        for stop in [GenerateStopReason.length, .cancelled, .interrupted, .steered] {
            draft.stop = stop
            XCTAssertThrowsError(try draft.finishedText())
        }
        draft.stop = .stop
        XCTAssertThrowsError(try draft.finishedText(loopPeriod: 2))
        XCTAssertEqual(try draft.finishedText(), "Незаконченная формула")
        XCTAssertThrowsError(try ModelDraft(stop: .stop).finishedText())
    }

    func testInterruptedSummaryKeepsSource() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = NotesRepository(directory: directory, includeExamples: false)
        let lines = [
            "Здесь подробно разбираются свойства сходящихся числовых рядов.",
            "Конечное число первых членов ряда не влияет на его сходимость.",
            "Частичные суммы ряда с неотрицательными членами не убывают."
        ]
        let note = try repository.addScan([ScannedPage(image: Data(), text: lines.joined(separator: "\n"))])
        let runtime = FakeModelRuntime()
        runtime.interruptSummary = true
        let model = LocalModelSession(runtime: runtime)
        await model.restoreInstalled()
        let queue = SummaryQueue(repository: repository, model: model)
        let task = try XCTUnwrap(queue.start())
        await task.value
        XCTAssertEqual(runtime.prompts.count, 1)
        XCTAssertEqual(repository.note(id: note.id)?.summary, lines)
        XCTAssertTrue(queue.summaryErrors.isEmpty)
    }

    func testEditingOneBlockPreservesOtherBlocks() {
        let lines = [ScanBlock(text: "Начало", bounds: CGRect(x: 0.1, y: 0.8, width: 0.7, height: 0.05)),
                     ScanBlock(text: "Конец", bounds: CGRect(x: 0.1, y: 0.2, width: 0.7, height: 0.05))]
        var page = ScannedPage(image: Data(), blocks: TextRecognizer.group(lines))
        XCTAssertEqual(page.text, "Начало\nКонец")
        guard page.blocks.count == 2 else { return XCTFail("Expected two blocks") }
        page.blocks[1].text = "Исправлено"
        XCTAssertEqual(page.text, "Начало\nИсправлено")
        XCTAssertEqual(ScannedPage(image: Data(), blocks: []).blocks.count, 1)
    }

    func testDutyCycleChangesBetweenSlices() {
        let clock = DutyCycleTestClock()
        let duty = makeDutyCycle(clock)

        duty.beginPrefill()
        clock.now += 0.06
        duty.finishWorkSlice()
        XCTAssertEqual(clock.fences, 0)
        XCTAssertEqual(duty.metrics.pausedSeconds, 0)

        clock.thermal = .fair
        clock.now += 0.06
        duty.finishWorkSlice()
        XCTAssertEqual(duty.metrics.pausedSeconds, 0.02, accuracy: 0.001)

        clock.thermal = .serious
        clock.now += 0.06
        duty.finishWorkSlice()
        XCTAssertEqual(duty.metrics.pausedSeconds, 0.08, accuracy: 0.001)
        XCTAssertEqual(duty.metrics.pauses, 2)
        XCTAssertEqual(clock.fences, 2)

        clock.thermal = .nominal
        clock.now += 0.06
        duty.finishWorkSlice()
        XCTAssertEqual(duty.metrics.pauses, 2)
    }

    func testFiftyPercentWaitsForAWorkBurstThenRestsForAnEqualInterval() {
        let clock = DutyCycleTestClock()
        let duty = makeDutyCycle(clock, mode: .target(percent: 50))
        duty.beginPrefill()

        clock.now += 0.03
        duty.finishWorkSlice()
        XCTAssertEqual(clock.fences, 0)
        clock.now += 0.03
        duty.finishWorkSlice()

        XCTAssertEqual(clock.fences, 1)
        XCTAssertEqual(duty.metrics.pacedWorkSeconds, 0.06, accuracy: 0.001)
        XCTAssertEqual(duty.metrics.pausedSeconds, 0.06, accuracy: 0.001)
    }

    func testCriticalPausesAndResumesWithoutEndingTheRun() {
        let clock = DutyCycleTestClock()
        clock.thermal = .critical
        clock.coolAfterSleeping = true
        let duty = makeDutyCycle(clock, mode: .fixed)

        duty.beginPrefill()

        XCTAssertEqual(duty.metrics.pauses, 1)
        XCTAssertEqual(duty.metrics.pausedSeconds, 0.05, accuracy: 0.001)
        XCTAssertEqual(clock.fences, 1)
        XCTAssertEqual(clock.thermal, .nominal)
    }

    private func makeDutyCycle(_ clock: DutyCycleTestClock, mode: GPUDutyCycle.Mode = .adaptive) -> GPUDutyCycle {
        GPUDutyCycle(
            mode: mode,
            thermalState: { clock.thermal },
            uptime: { clock.now },
            sleep: { duration in
                clock.now += duration
                if clock.coolAfterSleeping { clock.thermal = .nominal }
            },
            synchronize: { clock.fences += 1 }
        )
    }

    func testPhysicalDeviceBenchmark() async throws {
        #if targetEnvironment(simulator)
        throw XCTSkip("MLX requires a physical iPhone.")
        #else
        guard let selection = ProcessInfo.processInfo.environment["KONSPEKT_BENCH_MODEL"],
              !selection.isEmpty else { throw XCTSkip("Set KONSPEKT_BENCH_MODEL to run the benchmark.") }
        let models = LocalModel.available.filter { selection == "all" || $0.id == selection }
        guard !models.isEmpty else { return XCTFail("Unknown benchmark model: \(selection)") }
        let prompt = """
            Конспект: Замер проводили трижды. Первый раз вышло 18 секунд, второй — 24,
            третий — 21. Для отчёта преподаватель попросил указать все три результата.
            Перечисли три результата по порядку и кратко объясни, зачем проводят повторные замеры.
            """
        for model in models {
            let runtime = MLXLocalModelRuntime()
            defer { runtime.unload() }
            let beforeLoad = physicalFootprintMiB()
            let startLoad = ProcessInfo.processInfo.systemUptime
            try await runtime.load(model) { _ in }
            let afterLoad = physicalFootprintMiB()
            print("BENCH model=\(model.id) prepare_s=\(ProcessInfo.processInfo.systemUptime - startLoad) footprint_before_mib=\(beforeLoad ?? -1) footprint_loaded_mib=\(afterLoad ?? -1)")
            for run in 0...3 {
                let start = ProcessInfo.processInfo.systemUptime
                let thermalBefore = ProcessInfo.processInfo.thermalState
                var firstTextTime: TimeInterval?
                var completion: GenerateCompletionInfo?
                var answer = ""
                try await runtime.generate(
                    for: prompt, mode: .fixed, maxTokens: 128,
                    instructions: "Отвечай кратко и по-русски."
                ) { event in
                    switch event {
                    case let .chunk(text) where !text.isEmpty:
                        if firstTextTime == nil { firstTextTime = ProcessInfo.processInfo.systemUptime - start }
                        answer += text
                    case let .info(info):
                        completion = info
                    default:
                        break
                    }
                }
                let info = try XCTUnwrap(completion)
                let first = try XCTUnwrap(firstTextTime)
                let thermalAfter = ProcessInfo.processInfo.thermalState
                print("BENCH model=\(model.id) run=\(run) first_text_s=\(first) input_tokens=\(info.promptTokenCount) prefill_tok_s=\(info.promptTokensPerSecond) output_tokens=\(info.generationTokenCount) decode_tok_s=\(info.tokensPerSecond) thermal_before=\(thermalBefore) thermal_after=\(thermalAfter) footprint_after_mib=\(physicalFootprintMiB() ?? -1)")
                print("BENCH answer=\(String(reflecting: answer))")
            }
        }
        #endif
    }

    private func physicalFootprintMiB() -> Int? {
        var info = task_vm_info_data_t()
        let capacity = MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size
        var count = mach_msg_type_number_t(capacity)
        let status = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: capacity) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        guard status == KERN_SUCCESS else { return nil }
        return Int(info.phys_footprint / 1_048_576)
    }

    #if targetEnvironment(simulator)
    func testSimulatorDoesNotStartMLX() async throws {
        let runtime = MLXLocalModelRuntime()
        let model = try XCTUnwrap(LocalModel.available.last)
        do {
            try await runtime.load(model) { _ in }
            XCTFail("MLX must not start in the simulator")
        } catch LocalModelError.simulatorUnsupported {
            // Expected: no download or GPU initialization.
        }
    }
    #endif

    func testBundledCatalogHasPinnedFiles() {
        XCTAssertEqual(LocalModel.available.count, 2)
        for model in LocalModel.available {
            XCTAssertEqual(model.revision.count, 40)
            XCTAssertTrue(model.files.contains { $0.name == "model.safetensors" })
            XCTAssertTrue(model.files.allSatisfy { $0.size > 0 && $0.sha256.count == 64 })
        }
    }

    func testManagerLoadsTestsAndUnloadsModel() async {
        let runtime = FakeModelRuntime()
        let manager = LocalModelViewModel(model: LocalModelSession(runtime: runtime))
        let model = LocalModel.available[0]
        await manager.load(model)
        XCTAssertEqual(manager.state, .ready(model))
        var partialResponses: [String] = []
        await manager.test { _ in
            XCTAssertTrue(manager.isTesting)
            partialResponses.append(manager.testResponse ?? "")
        }
        XCTAssertEqual(partialResponses, ["Ответ", "Ответ готов"])
        XCTAssertEqual(manager.testResponse, "Ответ готов")
        XCTAssertFalse(manager.isTesting)
        manager.unload()
        XCTAssertEqual(manager.state, .idle)
        XCTAssertTrue(runtime.didUnload)
    }

    func testSummariesWaitForModelRunInOrderAndPersist() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = NotesRepository(directory: directory, includeExamples: false)
        let intro = String(repeating: "Здесь подробно разбираются свойства сходящихся числовых рядов.\n", count: 3)
        let first = try repository.addScan([ScannedPage(image: Data(), text: intro + "Первая лекция.")])
        let second = try repository.addScan([ScannedPage(image: Data(), text: intro + "Вторая лекция.")])
        let runtime = FakeModelRuntime()
        let model = LocalModelSession(runtime: runtime)
        let queue = SummaryQueue(repository: repository, model: model)
        XCTAssertNil(queue.start())
        XCTAssertEqual(queue.pending.map(\.id), [first.id, second.id])

        await model.load(try XCTUnwrap(LocalModel.available.first))
        let worker = try XCTUnwrap(queue.start())
        XCTAssertNil(queue.start())
        await worker.value

        XCTAssertEqual(runtime.prompts.count, 2)
        XCTAssertTrue(runtime.prompts[0].hasSuffix("Первая лекция."))
        XCTAssertTrue(runtime.prompts[1].hasSuffix("Вторая лекция."))
        XCTAssertTrue(queue.pending.isEmpty)
        let reopened = NotesRepository(directory: directory, includeExamples: false)
        XCTAssertEqual(reopened.note(id: second.id)?.summary, ["Вторая лекция."])
        XCTAssertEqual(reopened.note(id: second.id)?.needsSummary, false)
    }

    func testPhotoNoteFromImportToReopen() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let scan = ScanViewModel()
        let names = ["OCRBenchmark-ru-lecture-clean", "OCRBenchmark-ru-data-clean"]
        let images = try names.map { name in
            try Data(contentsOf: XCTUnwrap(Bundle.main.url(forResource: name, withExtension: "png")))
        }
        await scan.addPages(count: images.count) { images[$0] }
        XCTAssertEqual(scan.pages.count, 2)
        XCTAssertTrue(scan.pages.first?.text.contains("Фурье") == true)
        XCTAssertTrue(scan.pages.last?.text.contains("23") == true)
        scan.move(1, by: -1)
        var page = try XCTUnwrap(scan.pages.first)
        page.text = "Замеры\nПервый замер: 18 секунд.\nВторой замер: 21 секунда."
        scan.update(page)
        let repository = NotesRepository(directory: directory, includeExamples: false)
        let note = try repository.addScan(scan.pages, title: "  Лекция  ")
        let model = LocalModelSession(runtime: FakeModelRuntime())
        let queue = SummaryQueue(repository: repository, model: model)
        await model.restoreInstalled()
        let worker = try XCTUnwrap(queue.start())
        await worker.value
        let restored = NotesRepository(directory: directory, includeExamples: false)
        let result = try XCTUnwrap(restored.note(id: note.id))
        XCTAssertEqual(result.title, "Лекция")
        XCTAssertTrue(result.rawText.hasPrefix(page.text))
        XCTAssertTrue(result.summary.contains("Первый замер: 18 секунд."))
        XCTAssertTrue(result.summary.joined().contains("Фурье"))
        XCTAssertFalse(result.needsSummary)
        XCTAssertEqual(try result.originals.map { try Data(contentsOf: $0) }, Array(images.reversed()))
    }

    func testScanTextKeepsSourceAndPageNumbers() {
        let lines = ["Сумма ряда конечна.", "Частичные суммы ограничены.", "Ряд сходится."]
        XCTAssertEqual(ScanText.select(lines, matching: "Частичные суммы растут."), [lines[1]])
        XCTAssertEqual(ScanText.select(lines, matching: ""), Set(lines))
        XCTAssertEqual(ScanText.lines("Для сходимости достаточно,\nчтобы суммы были ограничены."), ["Для сходимости достаточно, чтобы суммы были ограничены."])
        XCTAssertEqual(ScanText.kind("§ 2. Ряды"), .heading)
        XCTAssertEqual(ScanText.kind("Замер занял 21 секунду."), .fact)
        XCTAssertEqual(ScanText.formulas(in: ["", "Ряды\na = b"]).first?.page, 2)
        let source = String(repeating: "абвгд еёжз ", count: 1000)
        let sections = SummaryQueue.sections(source)
        XCTAssertEqual(sections.joined(), source)
        XCTAssertTrue(sections.allSatisfy { $0.count <= 4000 })
    }

    func testSharedModelRejectsConcurrentGenerationAndUnload() async throws {
        let runtime = FakeModelRuntime()
        let model = LocalModelSession(runtime: runtime)
        await model.load(try XCTUnwrap(LocalModel.available.first))

        var attempted = false
        runtime.onRespond = {
            attempted = true
            XCTAssertFalse(model.canGenerate)
            model.unload()
            do {
                try await model.respond(to: "Other request") { _ in }
                XCTFail("The model accepted a second request")
            } catch LocalModelError.busy {
                XCTAssertFalse(runtime.didUnload)
            } catch {
                XCTFail("Unexpected error: \(error)")
            }
        }
        defer { runtime.onRespond = nil }
        try await model.respond(to: "Active request") { _ in }
        XCTAssertTrue(attempted)
        XCTAssertEqual(runtime.prompts, ["Active request"])
        XCTAssertTrue(model.canGenerate)
    }

    func testVerifiedFilesAreReusedAndCanBeDeleted() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let model = LocalModel(id: "test/model", name: "Test", revision: "abc", size: "5 B", files: [
            ModelFile(name: "config.json", size: 5,
                      sha256: "2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824")
        ])
        let directory = root.appendingPathComponent(model.id).appendingPathComponent(model.revision)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("hello".utf8).write(to: directory.appendingPathComponent("config.json"))
        let store = ModelStore(root: root, baseURL: URL(string: "https://example.invalid")!)
        let resolved = try await store.download(model) { _ in }
        XCTAssertEqual(resolved.path, directory.path)
        try await store.remove(model)
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.path))
    }
}

@MainActor
private final class FakeModelRuntime: LocalModelRuntime {
    func loadInstalled() async throws -> LocalModel? { LocalModel.available.first }
    var didUnload = false
    var interruptSummary = false
    var prompts: [String] = []
    var onRespond: (() async -> Void)?
    func load(_ model: LocalModel, progress: @escaping @Sendable (Double) -> Void) async throws {
        progress(1)
    }
    func respond(to prompt: String, summary: Bool, onChunk: @escaping @MainActor (String) -> Void) async throws {
        prompts.append(prompt)
        if prompts.count == 1 { await onRespond?() }
        if summary && interruptSummary {
            onChunk("Частичные суммы")
            throw LocalModelError.incomplete
        }
        if summary { onChunk("Вторая лекция"); return }
        onChunk("Ответ")
        await Task.yield()
        onChunk(" готов")
    }
    func transcribe(_ crop: CGImage) async throws -> String { "Рукопись" }
    func unload() { didUnload = true }
    func remove(_ model: LocalModel) async throws {}
}


// All callbacks run synchronously on the test's calling thread.
private final class DutyCycleTestClock: @unchecked Sendable {
    var now: TimeInterval = 10
    var thermal = ProcessInfo.ThermalState.nominal
    var fences = 0
    var coolAfterSleeping = false
}
