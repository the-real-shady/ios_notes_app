import Foundation

@MainActor
final class NoteDetailViewModel: ObservableObject {
    enum Section: String, CaseIterable {
        case structure = "Главное", text = "Текст", original = "Оригинал"
    }
    @Published var section: Section = .structure
    @Published var selectedPage = 1
    @Published var showEdit = false
    @Published var draftSubject = ""
    @Published var draftTitle = ""
    @Published var draftText = ""

    func hasChanges(to note: Note) -> Bool {
        draftText != note.rawText || draftTitle != note.title || draftSubject != note.subject
    }

    func showOriginal(page: Int) {
        selectedPage = page
        section = .original
    }
}
