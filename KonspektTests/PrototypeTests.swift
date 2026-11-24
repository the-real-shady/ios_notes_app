import XCTest
@testable import Konspekt

@MainActor
final class PrototypeTests: XCTestCase {
    func testLibraryCombinesSearchAndSubject() {
        let model = LibraryViewModel()
        model.selectedSubject = "Матанализ"
        model.query = "Фурье"
        XCTAssertEqual(model.filteredNotes(MockNotesRepository.examples).map(\.title), ["Ряды Фурье"])
        model.query = "собственные"
        XCTAssertTrue(model.filteredNotes(MockNotesRepository.examples).isEmpty)
    }

    func testDemoScanCreatesAndEditsNote() {
        let repository = MockNotesRepository(notes: [])
        let scan = ScanViewModel()
        scan.captureDemoPage()
        scan.captureDemoPage()
        var note = repository.addDemoScan(pageCount: scan.pageCount)
        XCTAssertEqual(note.pageCount, 2)
        note.rawText = "Исправлено"
        repository.update(note)
        XCTAssertEqual(repository.note(id: note.id)?.rawText, "Исправлено")
    }

    func testEmptyQuestionIsNotSent() {
        let model = AskViewModel()
        model.question = "  \n "
        model.send()
        XCTAssertTrue(model.messages.isEmpty)
        model.question = "Пример"
        model.send()
        XCTAssertEqual(model.messages.count, 2)
        XCTAssertTrue(model.question.isEmpty)
    }

    func testFlashcardAdvancesAndHidesAnswer() {
        let model = StudyViewModel()
        model.isRevealed = true
        model.next(count: 3)
        XCTAssertEqual(model.index, 1)
        XCTAssertFalse(model.isRevealed)
    }
}
