import XCTest
@testable import Konspekt

@MainActor
final class StudyTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "ru_RU")
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }

    func testNewCardGoodMovesToNextLearningStep() {
        let next = StudyScheduler.schedule(CardProgress(), grade: .good, at: now)
        XCTAssertEqual(next.phase, .learning)
        XCTAssertEqual(next.step, 1)
        XCTAssertEqual(next.intervalDays, 0)
        XCTAssertEqual(next.due?.timeIntervalSince(now) ?? 0, 600, accuracy: 0.01)
        XCTAssertEqual(next.reviews.count, 1)
    }

    func testNewCardEasyGraduatesToReview() {
        let next = StudyScheduler.schedule(CardProgress(), grade: .easy, at: now)
        XCTAssertEqual(next.phase, .review)
        XCTAssertEqual(next.intervalDays, 4)
        XCTAssertEqual(next.repetitions, 1)
        XCTAssertEqual(next.due?.timeIntervalSince(now) ?? 0, 4 * 86_400, accuracy: 0.01)
    }

    func testReviewGoodMultipliesIntervalAndKeepsEase() {
        let progress = CardProgress(phase: .review, ease: 2.5, intervalDays: 10, repetitions: 3,
                                    due: now.addingTimeInterval(-86_400))
        let next = StudyScheduler.schedule(progress, grade: .good, at: now)
        XCTAssertEqual(next.phase, .review)
        XCTAssertEqual(next.intervalDays, 25)
        XCTAssertEqual(next.ease, 2.5, accuracy: 0.001)
        XCTAssertEqual(next.repetitions, 4)
        XCTAssertEqual(next.due?.timeIntervalSince(now) ?? 0, 25 * 86_400, accuracy: 0.01)
    }

    func testReviewAgainLapsesAndLowersEase() {
        let progress = CardProgress(phase: .review, ease: 2.5, intervalDays: 10, repetitions: 3, lapses: 0)
        let next = StudyScheduler.schedule(progress, grade: .again, at: now)
        XCTAssertEqual(next.phase, .relearning)
        XCTAssertEqual(next.lapses, 1)
        XCTAssertEqual(next.intervalDays, 5)
        XCTAssertEqual(next.ease, 2.3, accuracy: 0.001)
        XCTAssertEqual(next.due?.timeIntervalSince(now) ?? 0, 60, accuracy: 0.01)
        XCTAssertTrue(StudyScheduler.returnsWithinSession(next, at: now))
    }

    func testLearningCardGraduatesAfterGood() {
        let progress = CardProgress(phase: .learning, ease: 2.5, step: 1, due: now)
        let next = StudyScheduler.schedule(progress, grade: .good, at: now)
        XCTAssertEqual(next.phase, .review)
        XCTAssertEqual(next.intervalDays, 1)
        XCTAssertFalse(StudyScheduler.returnsWithinSession(next, at: now))
    }

    func testDeckStatsAndQueuePutDueBeforeNew() {
        let earlier = StudyCard(question: "A", answer: "",
                                progress: CardProgress(phase: .review, intervalDays: 5,
                                                       due: now.addingTimeInterval(-7_200)))
        let later = StudyCard(question: "B", answer: "",
                              progress: CardProgress(phase: .review, intervalDays: 12,
                                                     due: now.addingTimeInterval(-60)))
        let future = StudyCard(question: "F", answer: "",
                               progress: CardProgress(phase: .review, intervalDays: 30,
                                                      due: now.addingTimeInterval(86_400)))
        let learning = StudyCard(question: "L", answer: "",
                                 progress: CardProgress(phase: .learning, due: now.addingTimeInterval(-120)))
        let fresh = StudyCard(question: "N", answer: "")
        let deck = CardDeck(title: "Тема", topic: "Предмет",
                            cards: [fresh, future, later, earlier, learning])

        let stats = StudyMetrics.stats(for: deck, at: now)
        XCTAssertEqual(stats.newCount, 1)
        XCTAssertEqual(stats.learningCount, 1)
        XCTAssertEqual(stats.youngCount, 2)
        XCTAssertEqual(stats.matureCount, 1)
        XCTAssertEqual(stats.reviewDueCount, 2)
        XCTAssertEqual(stats.learningDueCount, 1)
        XCTAssertEqual(stats.dueCount, 3)
        XCTAssertEqual(stats.total, 5)
        XCTAssertEqual(stats.learnedCount, 3)

        XCTAssertEqual(StudyMetrics.queue(for: deck, at: now).map(\.question), ["A", "L", "B", "N"])
    }

    func testStreakCountsConsecutiveDaysAndToleratesEmptyToday() {
        let today = calendar.startOfDay(for: now)
        let card = StudyCard(question: "Q", answer: "", progress: CardProgress(
            reviews: [today.addingTimeInterval(3_600),
                      today.addingTimeInterval(-86_400 + 3_600),
                      today.addingTimeInterval(-2 * 86_400 + 3_600)]
        ))
        XCTAssertEqual(StudyMetrics.streak(cards: [card], at: now, calendar: calendar), 3)

        let yesterday = StudyCard(question: "Q", answer: "", progress: CardProgress(
            reviews: [today.addingTimeInterval(-86_400 + 3_600),
                      today.addingTimeInterval(-2 * 86_400 + 3_600)]
        ))
        XCTAssertEqual(StudyMetrics.streak(cards: [yesterday], at: now, calendar: calendar), 2)

        let stale = StudyCard(question: "Q", answer: "", progress: CardProgress(
            reviews: [today.addingTimeInterval(-2 * 86_400 + 3_600)]
        ))
        XCTAssertEqual(StudyMetrics.streak(cards: [stale], at: now, calendar: calendar), 0)
    }

    func testSessionRequeuesAgainAndFinishesOnGood() {
        let card = StudyCard(question: "Q", answer: "A")
        let base = card
        let viewModel = StudySessionViewModel(title: "Тема", cards: [card], now: { self.now },
            answer: { _, grade, date in
                var updated = base
                updated.progress = StudyScheduler.schedule(base.progress, grade: grade, at: date)
                return updated
            })

        viewModel.grade(.again)
        XCTAssertEqual(viewModel.answers, 1)
        XCTAssertEqual(viewModel.queue.count, 1)
        XCTAssertEqual(viewModel.completed, 0)
        XCTAssertFalse(viewModel.finished)
        XCTAssertEqual(viewModel.current?.id, card.id)

        viewModel.reveal()
        XCTAssertTrue(viewModel.isRevealed)
        viewModel.grade(.good)
        XCTAssertEqual(viewModel.answers, 2)
        XCTAssertEqual(viewModel.completed, 1)
        XCTAssertTrue(viewModel.finished)
        XCTAssertEqual(viewModel.gradeCount(.again), 1)
        XCTAssertEqual(viewModel.gradeCount(.good), 1)
    }

    func testRepositoryPersistsAnswerProgress() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = StudyRepository(directory: directory, includeExamples: true, now: now)
        let deck = try XCTUnwrap(repository.decks.first)
        let card = try XCTUnwrap(deck.cards.first)
        let before = card.progress.intervalDays

        let updated = try XCTUnwrap(repository.answer(cardID: card.id, grade: .good, at: now))
        XCTAssertGreaterThan(updated.progress.intervalDays, before)

        let reopened = StudyRepository(directory: directory, includeExamples: true, now: now)
        XCTAssertEqual(reopened.decks.count, repository.decks.count)
        let restored = try XCTUnwrap(reopened.deck(id: deck.id)?.cards.first { $0.id == card.id })
        XCTAssertEqual(restored.progress.intervalDays, updated.progress.intervalDays)
        XCTAssertEqual(restored.progress.phase, updated.progress.phase)
        XCTAssertEqual(restored.progress.due, updated.progress.due)
    }

    func testTopicsSearchAndOverviewFollowSelection() {
        let decks = StudyRepository.examples(at: now)
        let viewModel = StudyViewModel()
        XCTAssertEqual(viewModel.topics(in: decks), ["Матанализ", "Линейная алгебра", "Дискретка"])

        viewModel.selectedTopic = "Матанализ"
        XCTAssertEqual(viewModel.visibleDecks(decks).map(\.title), ["Ряды Фурье", "Пределы функций"])
        XCTAssertEqual(viewModel.overview(in: decks, at: now).deckCount, 2)

        viewModel.query = "Парсеваля"
        XCTAssertEqual(viewModel.visibleDecks(decks).map(\.title), ["Ряды Фурье"])

        viewModel.selectedTopic = nil
        XCTAssertEqual(viewModel.overview(in: decks, at: now).deckCount, 4)
        XCTAssertEqual(viewModel.topics(in: []), [])
    }

    func testExampleOverviewCounts() {
        let decks = StudyRepository.examples(at: now)
        let overview = StudyMetrics.overview(decks: decks, at: now, calendar: calendar)
        XCTAssertEqual(overview.deckCount, 4)
        XCTAssertEqual(overview.totalCards, 19)
        XCTAssertEqual(overview.newCount, 7)
        XCTAssertEqual(overview.learningCount, 4)
        XCTAssertEqual(overview.matureCount, 3)
        XCTAssertEqual(overview.todayCount, overview.dueCount + overview.newCount)
        XCTAssertEqual(overview.dueCount, 9)
        XCTAssertEqual(overview.activity.count, 7)
        XCTAssertEqual(overview.streak, 4)
        XCTAssertEqual(overview.learnedFraction, 8.0 / 19.0, accuracy: 0.0001)
    }

    func testRussianPlurals() {
        XCTAssertEqual(StudyFormat.cards(1), "1 карточка")
        XCTAssertEqual(StudyFormat.cards(2), "2 карточки")
        XCTAssertEqual(StudyFormat.cards(5), "5 карточек")
        XCTAssertEqual(StudyFormat.cards(21), "21 карточка")
        XCTAssertEqual(StudyFormat.cards(12), "12 карточек")
        XCTAssertEqual(StudyFormat.interval(600), "10 мин")
    }
}
