import Combine
import Foundation

@MainActor
final class LocalModelViewModel: ObservableObject {
    @Published private(set) var isTesting = false
    @Published private(set) var testResponse: String?
    @Published private(set) var testError: String?
    private let model: LocalModelSession
    private var modelObservation: AnyCancellable?

    init(model: LocalModelSession) {
        self.model = model
        modelObservation = model.objectWillChange.sink { [weak self] _ in
            self?.objectWillChange.send()
        }
    }

    var state: LocalModelSession.State { model.state }
    var isBusy: Bool { model.isBusy }

    func load(_ selected: LocalModel) async {
        guard !isBusy else { return }
        clearTest()
        await model.load(selected)
    }

    func test(onChunk: (@MainActor (String) -> Void)? = nil) async {
        guard model.canGenerate else { return }
        isTesting = true
        clearTest()
        defer { isTesting = false }
        do {
            try await model.respond(to: "Объясни, как превратить записи с лекции в конспект для повторения. Дай три шага и короткий пример.") { chunk in
                self.testResponse = (self.testResponse ?? "") + chunk
                onChunk?(chunk)
            }
        } catch {
            testError = error.localizedDescription
        }
    }

    func unload() {
        guard !isBusy else { return }
        model.unload()
        clearTest()
    }

    func remove(_ selected: LocalModel) async {
        guard !isBusy else { return }
        clearTest()
        await model.remove(selected)
    }

    private func clearTest() {
        testResponse = nil
        testError = nil
    }
}
