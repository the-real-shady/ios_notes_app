import Foundation

extension UUID {
    // IDs reserved for seeded notes, OCR fixtures and the two demo scans.
    var isSampleNote: Bool {
        let value = uuidString
        return (value.hasPrefix("00000000-0000-4000-8000-") && (1...13).contains(Int(value.suffix(12)) ?? 0))
            || value == "A1B3BDA7-5E1C-44A1-9B72-4758549F1091"
            || value == "32FA8D78-A562-48F9-ACBA-80C33BD496B3"
    }
}

struct ReviewQuestion: Codable, Hashable {
    let question: String
    let answer: String
}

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
    var questions: [ReviewQuestion]?
    var cloudGenerated = false
    var sourceChanged = false
    var reviewPages: [Int] = []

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
