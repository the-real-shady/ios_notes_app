import Foundation

@MainActor
final class LibraryViewModel: ObservableObject {
    @Published var query = ""
    @Published var selectedSubject: String?
    @Published var newestFirst = true
    @Published var showFilters = false

    func subjects(in notes: [Note]) -> [String] {
        notes.reduce(into: [String]()) { subjects, note in
            if !subjects.contains(note.subject) { subjects.append(note.subject) }
        }
    }

    func filteredNotes(_ notes: [Note]) -> [Note] {
        let search = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let compact = search.filter { !$0.isWhitespace }
        let result = notes.filter { note in
            guard selectedSubject == nil || note.subject == selectedSubject else { return false }
            return search.isEmpty || [note.title, note.subject, note.rawText].contains { $0.localizedCaseInsensitiveContains(search) }
                || note.summary.contains { $0.localizedCaseInsensitiveContains(search) }
                || note.formulas.contains { $0.text.filter { !$0.isWhitespace }.localizedCaseInsensitiveContains(compact) }
        }
        return newestFirst ? result : result.reversed()
    }
}
