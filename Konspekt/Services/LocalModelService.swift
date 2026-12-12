import Foundation
import MLX
import MLXHuggingFace
import MLXLLM
import MLXLMCommon
#if DEBUG
import MLXVLM
#endif
import Tokenizers
import os

struct ModelFile: Decodable, Equatable, Sendable {
    let name: String
    let size: Int64
    let sha256: String
}

struct LocalModel: Identifiable, Decodable, Equatable, Sendable {
    let id: String
    let name: String
    let revision: String
    let size: String
    let files: [ModelFile]

    static let available: [LocalModel] = {
        guard let url = Bundle.main.url(forResource: "Models", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let models = try? JSONDecoder().decode([LocalModel].self, from: data) else { return [] }
        return models
    }()
}

@MainActor
protocol LocalModelRuntime {
    func load(_ model: LocalModel, progress: @escaping @Sendable (Double) -> Void) async throws
    func respond(to prompt: String, selectionOnly: Bool, onChunk: @escaping @MainActor (String) -> Void) async throws
    func loadInstalled() async throws -> LocalModel?
    func unload()
    func remove(_ model: LocalModel) async throws
}

@MainActor
final class MLXLocalModelRuntime: LocalModelRuntime {
    private var container: ModelContainer?
    private let store = ModelStore()
    nonisolated static let responseTokenLimit = 2_048

    func load(_ model: LocalModel, progress: @escaping @Sendable (Double) -> Void) async throws {
        #if targetEnvironment(simulator)
        throw LocalModelError.simulatorUnsupported
        #else
        // MLX 0.33 still includes Metal code known to abort on iOS 17.
        guard #available(iOS 18, *) else { throw LocalModelError.unsupportedSystem }
        container = nil
        let directory = try await store.download(model, progress: progress)
        try await loadTextModel(from: directory)
        #endif
    }

    func loadInstalled() async throws -> LocalModel? {
        #if !targetEnvironment(simulator)
        guard #available(iOS 18, *) else { return nil }
        for model in LocalModel.available {
            if let directory = try await store.installedDirectory(for: model) {
                try await loadTextModel(from: directory)
                return model
            }
        }
        #endif
        return nil
    }

    private func loadTextModel(from directory: URL) async throws {
        #if !targetEnvironment(simulator)
        try await GPUDutyCycle.waitUntilCool()
        try Task.checkCancellation()
        container = try await LLMModelFactory.shared.loadContainer(
            from: directory,
            using: #huggingFaceTokenizerLoader()
        )
        #endif
    }

    #if DEBUG
    func loadVision(_ model: LocalModel) async throws {
        #if targetEnvironment(simulator)
        throw LocalModelError.simulatorUnsupported
        #else
        guard #available(iOS 18, *) else { throw LocalModelError.unsupportedSystem }
        let directory = try await store.download(model) { _ in }
        try await GPUDutyCycle.waitUntilCool()
        container = try await VLMModelFactory.shared.loadContainer(
            from: directory, using: #huggingFaceTokenizerLoader()
        )
        #endif
    }
    #endif

    func respond(to prompt: String, selectionOnly: Bool, onChunk: @escaping @MainActor (String) -> Void) async throws {
        try await generate(
            for: prompt,
            maxTokens: selectionOnly ? 96 : Self.responseTokenLimit,
            temperature: selectionOnly ? 0 : 0.6
        ) { event in
            if case let .chunk(text) = event, !text.isEmpty { onChunk(text) }
        }
    }

    @discardableResult
    func generate(
        for prompt: String,
        images: [UserInput.Image] = [],
        imagePixelBudget: Int? = nil,
        mode: GPUDutyCycle.Mode = .adaptive,
        maxTokens: Int = responseTokenLimit,
        instructions: String = "Отвечай по-русски.",
        temperature: Float = 0.6,
        onEvent: @escaping @MainActor (Generation) -> Void
    ) async throws -> GPUDutyCycle.Metrics {
        guard let container else { throw LocalModelError.notLoaded }
        let dutyCycle = GPUDutyCycle(mode: mode)
        var parameters = GenerateParameters(maxTokens: maxTokens, temperature: temperature)
        parameters.prefill.prefix = { _ in dutyCycle.beginPrefill() }
        parameters.prefill.progress = { _, _ in dutyCycle.finishWorkSlice() }
        let components = GenerationComponents().appendingLogitProcessor {
            DecodePacer(dutyCycle: dutyCycle)
        }
        let session = ChatSession(
            container,
            instructions: instructions,
            generateParameters: parameters,
            components: components,
            processing: .init(maxPixels: imagePixelBudget),
            additionalContext: ["enable_thinking": false]
        )
        try await MLX.Stream.withNewDefaultStream(device: .gpu) {
            do {
                for try await event in session.streamDetails(to: prompt, images: images) {
                    onEvent(event)
                }
                try Task.checkCancellation()
            } catch {
                await session.synchronize()
                throw error
            }
        }
        return dutyCycle.metrics
    }

    func unload() { container = nil }
    func remove(_ model: LocalModel) async throws {
        container = nil
        try await store.remove(model)
    }
}

final class GPUDutyCycle: Sendable {
    enum Mode: Sendable {
        case adaptive
        case fixed
        case target(percent: Int)

        func activeFraction(at state: ProcessInfo.ThermalState) -> Double {
            switch state {
            case .nominal, .fair, .serious: break
            case .critical: return 0
            @unknown default: return 0
            }
            switch self {
            case .fixed: return 1
            case .target(let percent): return Double(percent) / 100
            case .adaptive:
                switch state {
                case .nominal: return 1
                case .fair: return 0.75
                case .serious: return 0.50
                default: return 0
                }
            }
        }
    }

    struct Metrics: Sendable {
        var pacedWorkSeconds: TimeInterval = 0
        var pausedSeconds: TimeInterval = 0
        var pauses = 0
        var targetChanges: [Int] = []
    }

    private struct Timing {
        var workStarted = ProcessInfo.processInfo.systemUptime
        var metrics = Metrics()
    }

    private static let workWindow: TimeInterval = 0.05
    private static let pollingInterval: TimeInterval = 0.05
    private let mode: Mode
    private let timing = OSAllocatedUnfairLock(initialState: Timing())
    private let thermalState: @Sendable () -> ProcessInfo.ThermalState
    private let uptime: @Sendable () -> TimeInterval
    private let sleep: @Sendable (TimeInterval) -> Void
    private let synchronize: @Sendable () -> Void

    init(
        mode: Mode,
        thermalState: @escaping @Sendable () -> ProcessInfo.ThermalState = { ProcessInfo.processInfo.thermalState },
        uptime: @escaping @Sendable () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
        sleep: @escaping @Sendable (TimeInterval) -> Void = { Thread.sleep(forTimeInterval: $0) },
        synchronize: @escaping @Sendable () -> Void = { MLX.Stream.gpu.synchronize() }
    ) {
        self.mode = mode
        self.thermalState = thermalState
        self.uptime = uptime
        self.sleep = sleep
        self.synchronize = synchronize
    }

    var metrics: Metrics { timing.withLock { $0.metrics } }

    static func waitUntilCool() async throws {
        while Mode.fixed.activeFraction(at: ProcessInfo.processInfo.thermalState) == 0 {
            try await Task.sleep(for: .milliseconds(250))
        }
        try Task.checkCancellation()
    }

    func beginPrefill() {
        // Tokenization precedes this callback and must not count as GPU work.
        let fraction = mode.activeFraction(at: thermalState())
        timing.withLock { state in
            state.workStarted = uptime()
            state.metrics.targetChanges = [Int((fraction * 100).rounded())]
        }
        if fraction == 0 { finishWorkSlice() }
    }

    func finishWorkSlice() {
        let now = uptime()
        let fraction = mode.activeFraction(at: thermalState())
        recordTarget(fraction)
        guard fraction < 1, !Task.isCancelled else {
            timing.withLock { $0.workStarted = now }
            return
        }
        let start = timing.withLock { $0.workStarted }
        guard fraction == 0 || now - start >= Self.workWindow else { return }

        // MLX pipelines evaluations. Drain this run's GPU stream before measuring
        // the work interval and allowing the next submission.
        synchronize()
        let workFinished = uptime()
        let workSeconds = max(0, workFinished - start)
        var didSleep = false
        while !Task.isCancelled {
            let currentFraction = mode.activeFraction(at: thermalState())
            if currentFraction != fraction { recordTarget(currentFraction) }
            let remaining = currentFraction == 0
                ? Self.pollingInterval
                : (workFinished + workSeconds * (1 / currentFraction - 1)) - uptime()
            guard remaining > 0 else { break }
            sleep(min(remaining, Self.pollingInterval))
            didSleep = true
        }

        let resumed = uptime()
        let paused = didSleep ? resumed - workFinished : nil
        timing.withLock {
            $0.metrics.pacedWorkSeconds += workSeconds
            if let paused {
                $0.metrics.pausedSeconds += paused
                $0.metrics.pauses += 1
            }
            $0.workStarted = resumed
        }
    }

    private func recordTarget(_ fraction: Double) {
        let percent = Int((fraction * 100).rounded())
        timing.withLock { state in
            if state.metrics.targetChanges.last != percent {
                state.metrics.targetChanges.append(percent)
            }
        }
    }
}

private struct DecodePacer: LogitProcessor {
    let dutyCycle: GPUDutyCycle

    func prompt(_ prompt: MLXArray) {}

    func process(logits: MLXArray) -> MLXArray {
        // The next forward is a lazy graph here. MLX submits it after this hook.
        dutyCycle.finishWorkSlice()
        return logits
    }

    func didSample(token: MLXArray) {}
}

enum LocalModelError: LocalizedError {
    case notLoaded
    case busy
    case simulatorUnsupported
    case unsupportedSystem

    var errorDescription: String? {
        switch self {
        case .notLoaded: "Сначала загрузите модель."
        case .busy: "Модель уже выполняет задачу."
        // libc++ Hardening assertion __s != nullptr failed:
        //    basic_string(const char*) detected nullptr
        case .simulatorUnsupported: "MLX не работает в симуляторе. Запустите приложение на iPhone."
        case .unsupportedSystem: "Для модели пока нужна iOS 18 или новее."
        }
    }
}
