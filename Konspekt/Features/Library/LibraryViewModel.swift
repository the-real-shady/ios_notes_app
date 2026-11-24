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
        let result = notes.filter { note in
            let subjectMatches = selectedSubject == nil || note.subject == selectedSubject
            let searchMatches = search.isEmpty || [note.title, note.subject, note.rawText]
                .contains { $0.localizedCaseInsensitiveContains(search) }
            return subjectMatches && searchMatches
        }
        return newestFirst ? result : result.reversed()
    }
}
