import Foundation
import CoreGraphics

@MainActor
final class LocalModelSession: ObservableObject {
    enum State: Equatable {
        case idle
        case loading(LocalModel, Double)
        case ready(LocalModel)
        case failed(String)
    }

    @Published private(set) var state: State = .idle
    @Published private(set) var isGenerating = false
    @Published private var isRemoving = false
    private let runtime: any LocalModelRuntime
    @Published private(set) var isRestoring = false
    private var operationID = UUID()

    init(runtime: (any LocalModelRuntime)? = nil) {
        self.runtime = runtime ?? MLXLocalModelRuntime()
    }

    var isBusy: Bool {
        if case .loading = state { return true }
        return isGenerating || isRemoving || isRestoring
    }

    var canGenerate: Bool {
        if case .ready = state { return !isBusy }
        return false
    }

    func restoreInstalled() async {
        guard state == .idle, !isBusy else { return }
        isRestoring = true
        defer { isRestoring = false }
        do {
            if let installed = try await runtime.loadInstalled() { state = .ready(installed) }
        } catch is CancellationError {
            return
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    func load(_ model: LocalModel) async {
        guard !isBusy else { return }
        let id = UUID()
        operationID = id
        state = .loading(model, 0)
        do {
            try await runtime.load(model) { [weak self] value in
                Task { @MainActor in
                    guard let self, self.operationID == id,
                          case .loading = self.state else { return }
                    self.state = .loading(model, min(max(value, 0), 1))
                }
            }
            state = .ready(model)
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    func respond(to prompt: String, summary: Bool = false, onChunk: @escaping @MainActor (String) -> Void) async throws {
        guard case .ready = state else { throw LocalModelError.notLoaded }
        guard !isBusy else { throw LocalModelError.busy }
        try Task.checkCancellation()
        isGenerating = true
        defer { isGenerating = false }
        try await runtime.respond(to: prompt, summary: summary, onChunk: onChunk)
    }

    func transcribe(_ image: CGImage, draftText: String) async throws -> String {
        try Task.checkCancellation()
        guard !isBusy else { throw LocalModelError.busy }
        isGenerating = true
        defer { isGenerating = false }
        do {
            let text = try await runtime.transcribe(image, draftText: draftText)
            state = .idle
            return text
        } catch {
            if (error as? LocalModelError) != .visionMissing { state = .idle }
            throw error
        }
    }

    func unload() {
        guard !isBusy else { return }
        runtime.unload()
        state = .idle
    }

    func remove(_ model: LocalModel) async {
        guard !isBusy else { return }
        isRemoving = true
        defer { isRemoving = false }
        runtime.unload()
        state = .idle
        do {
            try await runtime.remove(model)
        } catch {
            state = .failed(error.localizedDescription)
        }
    }
}
