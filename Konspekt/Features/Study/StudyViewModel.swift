import Foundation

@MainActor
final class StudyViewModel: ObservableObject {
    @Published private(set) var index = 0
    @Published var isRevealed = false

    func next(count: Int) {
        guard count > 0 else { return }
        index = (index + 1) % count
        isRevealed = false
    }
}
