import XCTest
@testable import Konspekt

@MainActor
final class PrototypeTests: XCTestCase {
    func testLibraryCombinesSearchAndSubject() {
        let model = LibraryViewModel()
        model.selectedSubject = "Матанализ"
        model.query = "Фурье"
        XCTAssertEqual(model.filteredNotes(NotesRepository.examples).map(\.title), ["Ряды Фурье"])
        model.query = "собственные"
        XCTAssertTrue(model.filteredNotes(NotesRepository.examples).isEmpty)
    }

    func testScanTextAndOriginalsSurviveReopeningStore() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = NotesRepository(directory: directory, includeExamples: false)
        let note = try repository.addScan([
            ScannedPage(image: Data([1]), text: "Ряды Фурье"),
            ScannedPage(image: Data([2]), text: "Коэффициенты ряда")
        ])
        XCTAssertEqual(note.pageCount, 2)
        XCTAssertEqual(note.rawText, "Ряды Фурье\n\nКоэффициенты ряда")
        XCTAssertEqual(note.originals.count, 2)
        try repository.updateText("Исправлено", for: note.id)
        let reopened = NotesRepository(directory: directory, includeExamples: false)
        let restored = try XCTUnwrap(reopened.note(id: note.id))
        XCTAssertEqual(restored.rawText, "Исправлено")
        XCTAssertEqual(restored.pageCount, 2)
        XCTAssertEqual(try restored.originals.map { try Data(contentsOf: $0) }, [Data([1]), Data([2])])
    }

    func testFlashcardAdvancesAndHidesAnswer() {
        let model = StudyViewModel()
        model.isRevealed = true
        model.next(count: 3)
        XCTAssertEqual(model.index, 1)
        XCTAssertFalse(model.isRevealed)
    }
}
