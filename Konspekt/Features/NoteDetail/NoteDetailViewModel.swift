import Foundation

@MainActor
final class NoteDetailViewModel: ObservableObject {
    enum Section: String, CaseIterable {
        case structure = "Структура", text = "Текст", original = "Оригинал"
    }
    @Published var section: Section = .structure
    @Published var selectedPage = 1
    @Published var showEdit = false
    @Published var draftText = ""

    func showOriginal(page: Int) {
        selectedPage = page
        section = .original
    }
}
