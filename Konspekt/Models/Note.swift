import Foundation

struct Note: Identifiable, Hashable {
    let id: UUID
    var title: String
    var subject: String
    var pageCount: Int
    var updatedLabel: String
    var summary: [String]
    var needsSummary: Bool
    var formulas: [NoteFormula]
    var rawText: String
    var originals: [URL]

    init(id: UUID = UUID(), title: String, subject: String, pageCount: Int,
         updatedLabel: String, summary: [String], formulas: [NoteFormula] = [],
         rawText: String, originals: [URL] = [], needsSummary: Bool = false) {
        self.id = id
        self.title = title
        self.subject = subject
        self.pageCount = pageCount
        self.updatedLabel = updatedLabel
        self.summary = summary
        self.needsSummary = needsSummary
        self.formulas = formulas
        self.rawText = rawText
        self.originals = originals
    }
}

struct NoteFormula: Identifiable, Hashable, Codable {
    let id: UUID
    var text: String
    var page: Int
    init(id: UUID = UUID(), text: String, page: Int) {
        self.id = id
        self.text = text
        self.page = page
    }
}

struct StudyCard: Identifiable, Hashable {
    let id = UUID()
    var question: String
    var answer: String
    var noteID: UUID
}
