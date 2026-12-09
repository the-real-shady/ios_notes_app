import Foundation

@MainActor
final class LocalModelSession: ObservableObject {
    enum State: Equatable {
        case idle
        case loading(LocalModel, Double)
        case ready(LocalModel)
        case failed(String)
    }

    @Published private(set) var state: State = .idle
    @Published private var isGenerating = false
    @Published private var isRemoving = false
    private let runtime: any LocalModelRuntime
    private var operationID = UUID()

    init(runtime: (any LocalModelRuntime)? = nil) {
        self.runtime = runtime ?? MLXLocalModelRuntime()
    }

    var isBusy: Bool {
        if case .loading = state { return true }
        return isGenerating || isRemoving
    }

    var canGenerate: Bool {
        if case .ready = state { return !isBusy }
        return false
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

    func respond(to prompt: String, onChunk: @escaping @MainActor (String) -> Void) async throws {
        guard case .ready = state else { throw LocalModelError.notLoaded }
        guard !isBusy else { throw LocalModelError.busy }
        try Task.checkCancellation()
        isGenerating = true
        defer { isGenerating = false }
        try await runtime.respond(to: prompt, onChunk: onChunk)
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
