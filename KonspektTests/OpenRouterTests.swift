import UIKit
import XCTest
@testable import Konspekt

@MainActor
final class OpenRouterTests: XCTestCase {
    func testCloudRequest() throws {
        let photo = UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8)).image { _ in }.pngData()!
        let request = try OpenRouter.request(image: photo, key: "test-only")
        let data = try XCTUnwrap(request.httpBody)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(request.url?.host, "openrouter.ai")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer test-only")
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("test-only"))
        XCTAssertEqual(json["max_tokens"] as? Int, 8192)
        XCTAssertEqual((json["reasoning"] as? [String: String])?["effort"], "minimal")
        XCTAssertThrowsError(try OpenRouter.request(image: Data(), key: "test-only"))
    }

    func testInvalidResponses() throws {
        for status in [401, 402, 429, 500] {
            XCTAssertThrowsError(try OpenRouter.decode(Data(), status: status)) {
                XCTAssertEqual($0 as? RouterError, .status(status))
            }
        }
        let page = #"{"title":"Ряд","text":"aₙ","summary":["Вывод"],"formulas":["aₙ"]}"#
        func result(_ finish: String, _ text: String) throws -> CloudPage {
            let data = try JSONSerialization.data(withJSONObject: ["choices":[["finish_reason":finish,"message":["content":text]]]])
            return try OpenRouter.decode(data, status: 200)
        }
        XCTAssertEqual(try result("stop", page).formulas, ["aₙ"])
        XCTAssertThrowsError(try result("length",page))
        XCTAssertThrowsError(try result("stop","{}"))
        XCTAssertThrowsError(try result("stop",page.replacingOccurrences(of: "Вывод", with: "")))
    }

    func testRetryAndPersistence() async throws {
        let vm = ScanViewModel()
        let image = UIGraphicsImageRenderer(size: CGSize(width: 5, height: 5)).image { _ in }.pngData()!
        await vm.addPages(count: 2) { _ in image }
        var calls = 0
        func read(_ data: Data) async throws -> CloudPage {
            calls += 1
            if calls == 2 { throw RouterError.status(429) }
            return CloudPage(title: "Тема", text: "Текст \(calls)", summary: ["Итог \(calls)"], formulas: ["x=\(calls)"])
        }
        do { _ = try await vm.cloudPages(read: read); XCTFail() } catch { XCTAssertEqual(error as? RouterError,.status(429)) }
        XCTAssertEqual(vm.pendingCount,2)
        XCTAssertEqual(vm.completedCount, 1)
        XCTAssertTrue(vm.isComplete(vm.pages[0]))
        XCTAssertFalse(vm.isComplete(vm.pages[1]))
        XCTAssertNil(vm.progress)
        let pages = try await vm.cloudPages(read: read)
        XCTAssertEqual(calls,3)
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let repo = NotesRepository(directory: dir, includeExamples: false)
        let note = try repo.addScan(pages)
        let saved = try XCTUnwrap(NotesRepository(directory: dir, includeExamples: false).note(id: note.id))
        XCTAssertEqual(saved.summary,["Итог 1","Итог 3"])
        XCTAssertEqual(saved.formulas.map(\.page),[1,2])
        XCTAssertEqual(saved.title,"Тема")
        XCTAssertFalse(saved.needsSummary)
        XCTAssertEqual(saved.originals.count,2)
    }

    func testResumeAfterReorderingAndRemovingPages() async throws {
        let vm = ScanViewModel()
        let image = UIGraphicsImageRenderer(size: CGSize(width: 5, height: 5)).image { _ in }.pngData()!
        await vm.addPages(count: 6) { _ in image }
        var calls = 0
        func read(_ data: Data) async throws -> CloudPage {
            calls += 1
            if calls == 4 { throw CancellationError() }
            return CloudPage(title: "Ряды", text: "Лист \(calls)", summary: ["Тезис"], formulas: [])
        }
        do {
            _ = try await vm.cloudPages(read: read)
            XCTFail("Ожидалась отмена")
        } catch is CancellationError {}
        XCTAssertEqual(vm.completedCount, 3)
        XCTAssertFalse(vm.isImporting)
        vm.move(0, by: 1)
        vm.remove(vm.pages[2])
        XCTAssertEqual(vm.completedCount, 2)
        let result = try await vm.cloudPages(read: read)
        XCTAssertEqual(calls, 7)
        XCTAssertEqual(result.map(\.text), ["Лист 2", "Лист 1", "Лист 5", "Лист 6", "Лист 7"])
        XCTAssertEqual(vm.completedCount, 5)
    }

    func testDraftSurvivesClosingAndOnlyRequestsMissingPages() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let image = UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8)).image { _ in }.pngData()!
        let first = ScanViewModel()
        first.openDraft(in: folder)
        first.title = "Ряды"
        await first.addPages(count: 6) { _ in image }
        var calls = 0
        func read(_ data: Data) async throws -> CloudPage {
            calls += 1
            if calls == 4 { throw RouterError.status(429) }
            return CloudPage(title: "Тема", text: "Лист \(calls)", summary: ["Итог"], formulas: [])
        }
        do { _ = try await first.cloudPages(read: read); XCTFail() }
        catch { XCTAssertEqual(error as? RouterError, .status(429)) }
        let next = ScanViewModel()
        next.openDraft(in: folder)
        XCTAssertEqual(next.pages.map(\.id), first.pages.map(\.id))
        XCTAssertEqual(next.pages.first?.image, image)
        XCTAssertEqual(next.title, "Ряды")
        XCTAssertEqual(next.completedCount, 3)
        next.move(0, by: 1)
        next.remove(try XCTUnwrap(next.pages.last))
        let restored = ScanViewModel()
        restored.openDraft(in: folder)
        let result = try await restored.cloudPages(read: read)
        XCTAssertEqual(calls, 6)
        XCTAssertEqual(result.map(\.text), ["Лист 2", "Лист 1", "Лист 3", "Лист 5", "Лист 6"])
        let afterSaveError = ScanViewModel()
        afterSaveError.openDraft(in: folder)
        _ = try await afterSaveError.cloudPages(read: read)
        XCTAssertEqual(calls, 6)
        try afterSaveError.clearDraft()
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.path))
    }

    func testNoSummaryDoesNotBlockOtherPagesOrLoseFormulasOnEdit() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let responses = [
            CloudPage(title: "Ряды", text: "Текст", summary: ["Вывод"], formulas: []),
            CloudPage(title: "", text: "", summary: [], formulas: ["∑aₙ"]),
            CloudPage(title: "", text: "Продолжение", summary: [], formulas: []),
            CloudPage(title: "", text: "", summary: [], formulas: [])
        ]
        let pages = try responses.map { item -> ScannedPage in
            let content = String(decoding: try JSONEncoder().encode(item), as: UTF8.self)
            let data = try JSONSerialization.data(withJSONObject: ["choices":[["finish_reason":"stop","message":["content":content]]]])
            var page = ScannedPage(image: Data([1]), text: item.text)
            page.cloud = try OpenRouter.decode(data, status: 200)
            return page
        }
        let repo = NotesRepository(directory: folder, includeExamples: false)
        let note = try repo.addScan(pages)
        XCTAssertEqual(note.formulas.first?.page, 2)
        XCTAssertEqual(note.summary, ["Вывод"])
        XCTAssertTrue(note.rawText.contains("Продолжение"))
        try repo.updateText(note.rawText + "!", for: note.id)
        try repo.saveSummary(["Устаревший ответ"], for: note.id, source: note.rawText)
        let saved = try XCTUnwrap(NotesRepository(directory: folder, includeExamples: false).note(id: note.id))
        XCTAssertTrue(saved.sourceChanged)
        XCTAssertFalse(saved.needsSummary)
        XCTAssertEqual(saved.summary, note.summary)
        XCTAssertEqual(saved.formulas, note.formulas)
        XCTAssertEqual(saved.reviewPages, [2,3,4])
        XCTAssertEqual(saved.originals.count, 4)
    }

    func testLocalEditsRetainResultsUntilMatchingSummaryArrives() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let repo = NotesRepository(directory: folder, includeExamples: false)
        let note = try repo.addScan([ScannedPage(image: Data([1]), text: "Текст\nx=1")])
        try repo.saveSummary(["Первый"], for: note.id, source: note.rawText)
        let newText = "Правка\nx=2"
        try repo.updateText(newText, for: note.id)
        try repo.saveSummary(["Запоздалый"], for: note.id, source: note.rawText)
        XCTAssertEqual(repo.note(id: note.id)?.summary, ["Первый"])
        XCTAssertEqual(repo.note(id: note.id)?.formulas, note.formulas)
        try repo.saveSummary(["Второй"], for: note.id, source: newText)
        let updated = try XCTUnwrap(repo.note(id: note.id))
        XCTAssertEqual(updated.summary, ["Второй"])
        XCTAssertEqual(updated.formulas.first?.text, "x=2")
        XCTAssertFalse(updated.sourceChanged)
    }
}

extension OpenRouterTests {
    func testAcrossPageBoundary() async throws {
        let photo = UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8)).image { _ in }.pngData()!
        let scan = ScanViewModel()
        await scan.addPages(count: 2) { _ in photo }
        let first = CloudPage(title: "Предел", text: "Если x > 0,", summary: ["Если x > 0,"], formulas: ["x > 0"])
        let second = CloudPage(title: "", text: "то x² > 0.", summary: ["то x² > 0."], formulas: ["x² > 0"])
        var contexts: [CloudPage?] = []
        let pages = try await scan.cloudPages(readWithContext: { bytes, previous in
            contexts.append(previous)
            let request = try OpenRouter.request(image: bytes, key: "test", previous: previous)
            let body = String(decoding: try XCTUnwrap(request.httpBody), as: UTF8.self)
            XCTAssertEqual(body.contains("Если x > 0,"), previous != nil)
            return contexts.count == 1 ? first : second
        })
        XCTAssertEqual(contexts, [nil, first])
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let note = try NotesRepository(directory: dir, includeExamples: false).addScan(pages)
        XCTAssertEqual(note.summary, ["Если x > 0, то x² > 0."])
        XCTAssertEqual(note.formulas.map(\.page), [1, 2])
        XCTAssertEqual(note.rawText, first.text + "\n\n" + second.text)
        let other = CloudPage(title: "", text: "Графы", summary: ["Новая тема"], formulas: [])
        XCTAssertEqual(CloudPage.joinedSummary([first, other]), first.summary + other.summary)
    }

    func testTwentyPageImportAndOriginals() async throws {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "OCRBenchmarkHandwriting", withExtension: "png"))
        let scan = ScanViewModel()
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let draft = folder.appendingPathComponent("draft")
        scan.openDraft(in: draft)
        await scan.addPages(count: 20) { _ in try Data(contentsOf: url) }
        XCTAssertEqual(scan.pages.count, 20)
        XCTAssertTrue(scan.pages.allSatisfy(\.fileBacked))
        let original = try Data(contentsOf: url)
        for page in scan.pages {
            let image = try XCTUnwrap(PhotoPreview.thumbnail(CGImageSourceCreateWithData(page.image as CFData, nil))?.cgImage)
            XCTAssertLessThanOrEqual(max(image.width, image.height), 400)
        }
        try scan.saveDraft()
        let note = try NotesRepository(directory: folder, includeExamples: false).addScan(scan.pages)
        try scan.clearDraft()
        for page in scan.pages { scan.remove(page) }
        XCTAssertEqual(note.originals.count, 20)
        for file in note.originals { XCTAssertEqual(try Data(contentsOf: file), original) }
    }

    func testStudyCardsAndSearchFromRealNote() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let repo = StudyRepository(directory: dir, includeExamples: false)
        XCTAssertTrue(repo.decks.isEmpty)
        let note = Note(title: "Ряды", subject: "Анализ", pageCount: 1, updatedLabel: "",
                        summary: ["Сумма ряда конечна.", "Сумма ряда конечна."],
                        formulas: [NoteFormula(text: "x² = 4", page: 1)], rawText: "Лекция")
        let deck = try repo.createDeck(for: note)
        XCTAssertEqual(deck.cards.count, 2)
        XCTAssertEqual(deck.cards.map(\.answer), ["Сумма ряда конечна.", "x² = 4"])
        XCTAssertEqual(deck.cards.last?.question, "x² = …")
        let card = try XCTUnwrap(deck.cards.first)
        XCTAssertNotNil(repo.answer(cardID: card.id, grade: .good))
        let restored = StudyRepository(directory: dir, includeExamples: false)
        XCTAssertEqual(try restored.createDeck(for: note).id, deck.id)
        XCTAssertEqual(restored.decks.count, 1)
        XCTAssertEqual(restored.decks.first?.cards.first?.progress.answerCount, 1)
        let library = LibraryViewModel()
        for word in ["сумма", "x²=4"] {
            library.query = word
            XCTAssertEqual(library.filteredNotes([note]), [note])
        }
        library.selectedSubject = "Алгебра"
        XCTAssertTrue(library.filteredNotes([note]).isEmpty)
        XCTAssertFalse(note.id.isSampleNote)
        XCTAssertTrue(NotesRepository.examples.allSatisfy { $0.id.isSampleNote })
    }

    func testCardsKeepBoundsAndConditions() {
        let note = Note(title: "Ряды", subject: "Анализ", pageCount: 1, updatedLabel: "",
                        summary: ["Если ряд сходится, то его член стремится к нулю."],
                        formulas: [NoteFormula(text: "∑_{n=1}^∞ aₙ = S", page: 1)], rawText: "")
        XCTAssertEqual(StudyRepository.cards(for: note).map(\.question),
                       ["Если ряд сходится, то …", "∑_{n=1}^∞ aₙ = …"])
    }
}

extension OpenRouterTests {
    func testQuestionsPersistWithoutGeneratingExtraCards() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let pair = ReviewQuestion(question: "Когда ряд сходится?", answer: "Когда существует конечный предел частичных сумм.")
        let page = CloudPage(title: "Ряды", text: "Запись", summary: (1...7).map { "Пункт \($0)" },
                             formulas: ["S = 2"], cards: [pair, pair, ReviewQuestion(question: "При q = …", answer: "1")])
        let content = String(decoding: try JSONEncoder().encode(page), as: UTF8.self)
        let data = try JSONSerialization.data(withJSONObject: ["choices":[["finish_reason":"stop","message":["content":content]]]])
        var scan = ScannedPage(image: Data([1]), text: page.text)
        scan.cloud = try OpenRouter.decode(data, status: 200)
        let saved = try NotesRepository(directory: folder, includeExamples: false).addScan([scan])
        let note = try XCTUnwrap(NotesRepository(directory: folder, includeExamples: false).note(id: saved.id))
        XCTAssertEqual(note.questions, [pair])
        XCTAssertEqual(note.summary.count, 7)
        let deck = try StudyRepository(directory: folder, includeExamples: false).createDeck(for: note)
        XCTAssertEqual(deck.cards.map(\.question), [pair.question])
        XCTAssertEqual(deck.cards.map(\.answer), [pair.answer])
    }

    func testEmptyModelDeckDoesNotProduceFragments() {
        var note = Note(title: "Ряды", subject: "Анализ", pageCount: 1, updatedLabel: "",
                        summary: ["Ряд называется сходящимся"], formulas: ["x = 2"].map { NoteFormula(text: $0, page: 1) }, rawText: "")
        XCTAssertFalse(StudyRepository.cards(for: note).isEmpty)
        note.questions = []
        XCTAssertTrue(StudyRepository.cards(for: note).isEmpty)
    }
}

extension OpenRouterTests {
    func testSetBracesEscapedOnlyForTeX() throws {
        func parse(_ content: String) throws -> CloudPage {
            let data = try JSONSerialization.data(withJSONObject: [
                "choices": [["finish_reason": "stop", "message": ["content": content]]]
            ])
            return try OpenRouter.decode(data, status: 200)
        }
        let content = #"{"title":"A","text":"a\nb","summary":["$\{h_n\}$"],"formulas":["\\{x\\}"]}"#
        let page = try parse(content)
        XCTAssertEqual(page.summary, [#"$\{h_n\}$"#])
        XCTAssertEqual(page.formulas, [#"\{x\}"#])
        XCTAssertEqual(page.text, "a\nb")
        XCTAssertThrowsError(try parse(String(content.dropLast())))
    }
}

extension OpenRouterTests {
    func testBoundIndexInInfiniteSum() {
        let wrong = #"\sum_{n=1}^\infty \frac{1}{n(n+1)} = \sum_{n=1}^\infty \left(\frac1n-\frac1{n+1}\right) = 1 - \frac{1}{n+1} \xrightarrow[n\to\infty]{} 1"#
        XCTAssertTrue(SeriesCheck.mismatchedIndex(wrong))
        XCTAssertTrue(SeriesCheck.mismatchedIndex(#"\sum_{k=0}^{\infty} q^k = \frac{1-q^{k+1}}{1-q}"#))
        for valid in [
            #"\sum_{k=1}^N a_k = S_N"#,
            #"\sum_{n=1}^\infty a_n = \lim_{n\to\infty} S_n"#,
            #"\sum_{n=1}^\infty a_n = \sum_{n=1}^\infty b_n"#,
            #"\sum_{n=1}^\infty a_n = \ln 2"#,
            #"\sum_{n=1}^\infty \frac{1}{n(n+1)} = 1"#
        ] { XCTAssertFalse(SeriesCheck.mismatchedIndex(valid), valid) }
    }
}

extension OpenRouterTests {
    func testEditedCloudNoteAndDeckLifecycle() async throws {
        let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let notes = NotesRepository(directory: root, includeExamples: false)
        let study = StudyRepository(directory: root, includeExamples: false)
        let kept = ReviewQuestion(question: "Что такое ряд?", answer: "Сумма членов последовательности.")
        let old = ReviewQuestion(question: "Старый вопрос", answer: "Старый ответ")
        let fresh = ReviewQuestion(question: "Новый вопрос", answer: "Новый ответ")
        var page = ScannedPage(image: Data([1, 2]), text: "Исходная запись")
        page.cloud = CloudPage(title: "Ряды", text: page.text, summary: ["Было"], formulas: ["a_n"], cards: [kept, old])
        let note = try notes.addScan([page], subject: " Матан  ")
        XCTAssertEqual(note.subject, "Матан")
        let deck = try study.createDeck(for: note)
        _ = try XCTUnwrap(study.answer(cardID: deck.cards[0].id, grade: .good))
        try notes.updateText("Исправление", for: note.id, title: "Тема", subject: " Анализ ")
        let edited = try XCTUnwrap(notes.note(id: note.id))
        XCTAssertTrue(edited.sourceChanged)
        try study.sync(edited)
        XCTAssertEqual(study.deck(id: deck.id)?.topic, "Анализ")
        do {
            try await notes.regenerate(note.id) { _ in throw RouterError.status(429) }
            XCTFail("Ошибка запроса")
        } catch { XCTAssertEqual(error as? RouterError, .status(429)) }
        XCTAssertEqual(notes.note(id: note.id), edited)
        try await notes.regenerate(note.id) { text in
            XCTAssertEqual(text, "Исправление")
            return CloudPage(title: "Не менять", text: "", summary: ["Стало"], formulas: ["b_n"], cards: [kept, fresh])
        }
        let result = try XCTUnwrap(notes.note(id: note.id))
        XCTAssertEqual(result.rawText, "Исправление")
        XCTAssertEqual(result.title, "Тема")
        XCTAssertFalse(result.sourceChanged)
        try study.sync(result, replaceCards: true)
        let saved = try XCTUnwrap(NotesRepository(directory: root, includeExamples: false).note(id: note.id))
        XCTAssertEqual(saved.subject, "Анализ")
        XCTAssertEqual(saved.summary, ["Стало"])
        XCTAssertEqual(saved.formulas.first?.text, "b_n")
        XCTAssertEqual(saved.questions, [kept, fresh])
        let updated = try XCTUnwrap(StudyRepository(directory: root, includeExamples: false).deck(id: deck.id))
        XCTAssertEqual(updated.cards.map(\.question), [kept.question, fresh.question])
        XCTAssertEqual(updated.cards[0].progress.answerCount, 1)
        XCTAssertEqual(updated.cards[1].progress.answerCount, 0)
        try study.delete(deck.id)
        XCTAssertTrue(StudyRepository(directory: root, includeExamples: false).decks.isEmpty)
        let recreated = try study.createDeck(for: saved)
        try notes.delete(note.id)
        XCTAssertFalse(FileManager.default.fileExists(atPath: saved.originals[0].path))
        XCTAssertTrue(NotesRepository(directory: root, includeExamples: false).notes.isEmpty)
        XCTAssertEqual(study.deck(id: recreated.id)?.cards.count, 2)
    }

    func testSubjectDraftAndTextOnlyRefresh() async throws {
        let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let vm = ScanViewModel()
        vm.openDraft(in: root)
        vm.subject = "Топология"
        let photo = UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8)).image { _ in }.pngData()!
        await vm.addPages(count: 1) { _ in photo }
        try vm.saveDraft()
        let next = ScanViewModel()
        next.openDraft(in: root)
        XCTAssertEqual(next.subject, vm.subject)
        let request = try OpenRouter.regenerationRequest(text: "Edited note", key: "test")
        let body = String(decoding: try XCTUnwrap(request.httpBody), as: UTF8.self)
        XCTAssertTrue(body.contains("Edited note"))
        XCTAssertFalse(body.contains("image_url"))
    }
}
