import Combine
import Foundation
import SwiftData

@Model
final class StoredStudyCard {
    @Attribute(.unique) var id: UUID
    var deckID: UUID
    var question: String
    var answer: String
    var phase: String
    var ease: Double
    var intervalDays: Double
    var repetitions: Int
    var lapses: Int
    var step: Int
    var due: Date?
    var lastReviewed: Date?
    var answerCount: Int
    var reviewData: Data
    var position: Int

    init(card: StudyCard, deckID: UUID, position: Int) {
        id = card.id
        self.deckID = deckID
        question = card.question
        answer = card.answer
        phase = card.progress.phase.rawValue
        ease = card.progress.ease
        intervalDays = card.progress.intervalDays
        repetitions = card.progress.repetitions
        lapses = card.progress.lapses
        step = card.progress.step
        due = card.progress.due
        lastReviewed = card.progress.lastReviewed
        answerCount = card.progress.answerCount
        reviewData = (try? JSONEncoder().encode(card.progress.reviews)) ?? Data()
        self.position = position
    }

    func card() -> StudyCard {
        StudyCard(
            id: id,
            question: question,
            answer: answer,
            progress: CardProgress(
                phase: CardPhase(rawValue: phase) ?? .new,
                ease: ease,
                intervalDays: intervalDays,
                repetitions: repetitions,
                lapses: lapses,
                step: step,
                due: due,
                lastReviewed: lastReviewed,
                answerCount: answerCount,
                reviews: (try? JSONDecoder().decode([Date].self, from: reviewData)) ?? []
            )
        )
    }

    func apply(_ card: StudyCard) {
        question = card.question
        answer = card.answer
        phase = card.progress.phase.rawValue
        ease = card.progress.ease
        intervalDays = card.progress.intervalDays
        repetitions = card.progress.repetitions
        lapses = card.progress.lapses
        step = card.progress.step
        due = card.progress.due
        lastReviewed = card.progress.lastReviewed
        answerCount = card.progress.answerCount
        reviewData = (try? JSONEncoder().encode(card.progress.reviews)) ?? Data()
    }
}

@Model
final class StoredStudyDeck {
    @Attribute(.unique) var id: UUID
    var title: String
    var topic: String
    var noteID: UUID?
    var position: Int
    var createdAt: Date

    init(deck: CardDeck, position: Int) {
        id = deck.id
        title = deck.title
        topic = deck.topic
        noteID = deck.noteID
        self.position = position
        createdAt = .now
    }
}

@MainActor
final class StudyRepository: ObservableObject {
    @Published private(set) var decks: [CardDeck] = []
    @Published var openError: String?

    private var context: ModelContext?

    init(directory: URL = URL.applicationSupportDirectory.appendingPathComponent("Study", isDirectory: true),
         includeExamples: Bool = true, now: Date = .now) {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let schema = Schema([StoredStudyDeck.self, StoredStudyCard.self])
            let configuration = ModelConfiguration(schema: schema,
                                                   url: directory.appendingPathComponent("Study.store"),
                                                   cloudKitDatabase: .none)
            let container = try ModelContainer(for: schema, configurations: [configuration])
            let context = ModelContext(container)
            context.autosaveEnabled = false
            self.context = context
            #if DEBUG
            if includeExamples, try context.fetchCount(FetchDescriptor<StoredStudyDeck>()) == 0 {
                try Self.seed(into: context, now: now)
            }
            #endif
            decks = try Self.loadDecks(from: context)
            #if !DEBUG
            decks.removeAll { $0.noteID?.isSampleNote == true }
            #endif
        } catch {
            context = nil
            openError = "Не удалось открыть хранилище карточек."
            #if DEBUG
            decks = includeExamples ? Self.examples(at: now) : []
            #endif
        }
    }

    static func cards(for note: Note) -> [StudyCard] {
        if let questions = note.questions {
            return questions.map { StudyCard(question: $0.question, answer: $0.answer) }
        }
        // Local scans and notes saved before cloud questions were introduced.
        var seen = Set<String>()
        var cards: [StudyCard] = []
        let entries = note.summary.map { ($0, false) } + note.formulas.map { ($0.text, true) }
        for (entry, formula) in entries {
            let text = entry.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty, text != note.title, !text.contains("[?]"),
                  seen.insert(text).inserted else { continue }
            let question: String
            if !formula, let split = text.range(of: ", то ", options: .caseInsensitive) {
                question = String(text[..<split.lowerBound]) + ", то …"
            } else if !formula, let split = text.range(of: ", если ", options: .caseInsensitive) {
                question = String(text[..<split.lowerBound]) + ", если …"
            } else if !formula, let split = text.range(of: " при "), split.lowerBound != text.startIndex {
                question = String(text[..<split.lowerBound]) + " при …"
            } else if let sign = relation(in: text), sign != text.startIndex, text.index(after: sign) < text.endIndex {
                question = String(text[...sign]) + " …"
            } else {
                let words = text.split(whereSeparator: \.isWhitespace)
                guard words.count >= 3 else { continue }
                let end = words[min(7, words.count / 2) - 1].endIndex
                question = String(text[..<end]) + " …"
            }
            cards.append(StudyCard(question: question, answer: text))
        }
        return cards
    }

    // Skip bounds inside sums and limits, e.g. ∑_{n=1} or lim_{x→0}.
    private static func relation(in text: String) -> String.Index? {
        var depth = 0
        for index in text.indices {
            let character = text[index]
            if "({[".contains(character) { depth += 1 }
            else if ")}]".contains(character) { depth = max(0, depth - 1) }
            else if depth == 0 && "=⇒⇔→≤≥".contains(character) { return index }
        }
        return nil
    }

    func createDeck(for note: Note) throws -> CardDeck {
        if let existing = decks.first(where: { $0.noteID == note.id }) { return existing }
        guard let context else { throw CocoaError(.fileWriteUnknown) }
        let cards = Self.cards(for: note)
        guard !cards.isEmpty, !note.sourceChanged, !note.needsSummary else { throw CocoaError(.validationMissingMandatoryProperty) }
        let deck = CardDeck(title: note.title, topic: note.subject, noteID: note.id, cards: cards)
        do {
            context.insert(StoredStudyDeck(deck: deck, position: try context.fetchCount(FetchDescriptor<StoredStudyDeck>())))
            for (index, card) in cards.enumerated() {
                context.insert(StoredStudyCard(card: card, deckID: deck.id, position: index))
            }
            try context.save()
            decks.append(deck)
            return deck
        } catch {
            context.rollback()
            throw error
        }
    }

    func delete(_ id: UUID) throws {
        guard let context else { throw CocoaError(.fileWriteUnknown) }
        do {
            let cards = FetchDescriptor<StoredStudyCard>(predicate: #Predicate { $0.deckID == id })
            for card in try context.fetch(cards) { context.delete(card) }
            let query = FetchDescriptor<StoredStudyDeck>(predicate: #Predicate { $0.id == id })
            for deck in try context.fetch(query) { context.delete(deck) }
            try context.save()
            decks.removeAll { $0.id == id }
        } catch {
            context.rollback()
            throw error
        }
    }

    func sync(_ note: Note, replaceCards: Bool = false) throws {
        guard let index = decks.firstIndex(where: { $0.noteID == note.id }) else { return }
        guard let context else { throw CocoaError(.fileWriteUnknown) }
        var deck = decks[index]
        let id = deck.id
        guard let stored = try context.fetch(FetchDescriptor<StoredStudyDeck>(predicate: #Predicate { $0.id == id })).first
        else { throw CocoaError(.fileNoSuchFile) }
        do {
            stored.title = note.title
            stored.topic = note.subject
            deck.title = note.title
            deck.topic = note.subject
            let fresh = replaceCards ? Self.cards(for: note) : []
            if !fresh.isEmpty {
                let query = FetchDescriptor<StoredStudyCard>(predicate: #Predicate { $0.deckID == id })
                var old = try context.fetch(query)
                deck.cards = fresh.enumerated().map { position, card in
                    if let match = old.firstIndex(where: { $0.question == card.question && $0.answer == card.answer }) {
                        let retained = old.remove(at: match)
                        retained.position = position
                        return retained.card()
                    }
                    context.insert(StoredStudyCard(card: card, deckID: id, position: position))
                    return card
                }
                for card in old { context.delete(card) }
            }
            try context.save()
            decks[index] = deck
        } catch {
            context.rollback()
            throw error
        }
    }

    func deck(id: UUID) -> CardDeck? {
        decks.first { $0.id == id }
    }

    /// Записывает ответ на карточку и возвращает её обновлённое состояние.
    @discardableResult
    func answer(cardID: UUID, grade: StudyGrade, at now: Date = .now) -> StudyCard? {
        guard let deckIndex = decks.firstIndex(where: { $0.cards.contains { $0.id == cardID } }),
              let cardIndex = decks[deckIndex].cards.firstIndex(where: { $0.id == cardID }) else { return nil }
        var card = decks[deckIndex].cards[cardIndex]
        card.progress = StudyScheduler.schedule(card.progress, grade: grade, at: now)
        guard let context else { return nil }
        let descriptor = FetchDescriptor<StoredStudyCard>(predicate: #Predicate { $0.id == cardID })
        do {
            guard let stored = try context.fetch(descriptor).first else { return nil }
            stored.apply(card)
            try context.save()
        } catch {
            context.rollback()
            return nil
        }
        decks[deckIndex].cards[cardIndex] = card
        return card
    }

    private static func loadDecks(from context: ModelContext) throws -> [CardDeck] {
        let storedDecks = try context.fetch(
            FetchDescriptor<StoredStudyDeck>(sortBy: [SortDescriptor(\.position)])
        )
        let storedCards = try context.fetch(
            FetchDescriptor<StoredStudyCard>(sortBy: [SortDescriptor(\.position)])
        )
        let grouped = Dictionary(grouping: storedCards) { $0.deckID }
        return storedDecks.map { deck in
            CardDeck(id: deck.id, title: deck.title, topic: deck.topic, noteID: deck.noteID,
                     cards: (grouped[deck.id] ?? []).map { $0.card() })
        }
    }

    #if DEBUG
    private static func seed(into context: ModelContext, now: Date) throws {
        for (index, deck) in examples(at: now).enumerated() {
            context.insert(StoredStudyDeck(deck: deck, position: index))
            for (cardIndex, card) in deck.cards.enumerated() {
                context.insert(StoredStudyCard(card: card, deckID: deck.id, position: cardIndex))
            }
        }
        try context.save()
    }

    // MARK: - Примеры

    /// Наборы повторяют темы конспектов, чтобы экран «Учить» жил в той же
    /// структуре, что и библиотека: тема → наборы → карточки.
    static func examples(at now: Date) -> [CardDeck] {
        func ago(minutes: Double) -> Date { now.addingTimeInterval(-minutes * 60) }
        func inDays(_ days: Double) -> Date { now.addingTimeInterval(days * 86_400) }
        func history(_ daysAgo: [Double] = [], hoursAgo: [Double] = []) -> [Date] {
            daysAgo.map { now.addingTimeInterval(-$0 * 86_400) }
                + hoursAgo.map { now.addingTimeInterval(-$0 * 3_600) }
        }

        let fourier = CardDeck(
            id: UUID(uuidString: "10000000-0000-4000-8000-000000000001")!,
            title: "Ряды Фурье",
            topic: "Матанализ",
            noteID: UUID(uuidString: "00000000-0000-4000-8000-000000000001")!,
            cards: [
                StudyCard(question: "Что описывает ряд Фурье?",
                          answer: "Представление периодической функции как суммы тригонометрических функций.",
                          progress: reviewProgress(interval: 34, ease: 2.6, due: inDays(12), repetitions: 5,
                                                   reviews: history([22, 27, 31]))),
                StudyCard(question: "К чему сходится ряд в точке разрыва?",
                          answer: "К среднему односторонних пределов при выполнении необходимых условий.",
                          progress: reviewProgress(interval: 5, ease: 2.4, due: ago(minutes: 30), repetitions: 3,
                                                   reviews: history([5, 6, 8]))),
                StudyCard(question: "Что связывает равенство Парсеваля?",
                          answer: "Сумму квадратов коэффициентов ряда и интеграл от квадрата функции.",
                          progress: learningProgress(step: 0, due: ago(minutes: 2), ease: 2.5,
                                                     reviews: history([3, 2, 1], hoursAgo: [0.2, 0.05]))),
                StudyCard(question: "Как вычисляются коэффициенты ряда Фурье?",
                          answer: "По формулам Эйлера — Фурье: интегралами от произведения функции на косинус или синус."),
                StudyCard(question: "При каких условиях функция раскладывается в ряд Фурье?",
                          answer: "Достаточно кусочной гладкости и периодичности — условия Дирихле.")
            ]
        )

        let eigen = CardDeck(
            id: UUID(uuidString: "10000000-0000-4000-8000-000000000002")!,
            title: "Собственные числа",
            topic: "Линейная алгебра",
            noteID: UUID(uuidString: "00000000-0000-4000-8000-000000000002")!,
            cards: [
                StudyCard(question: "Что такое собственный вектор?",
                          answer: "Ненулевой вектор, который при действии оператора переходит в пропорциональный себе.",
                          progress: reviewProgress(interval: 28, ease: 2.5, due: inDays(-2), repetitions: 6,
                                                   reviews: history([30, 32]))),
                StudyCard(question: "Как находят собственные значения?",
                          answer: "Из характеристического уравнения det(A − λE) = 0.",
                          progress: reviewProgress(interval: 12, ease: 2.3, due: inDays(3), repetitions: 4,
                                                   reviews: history([12, 15]))),
                StudyCard(question: "Что такое характеристическое уравнение?",
                          answer: "Уравнение det(A − λE) = 0, корни которого — собственные значения.",
                          progress: reviewProgress(interval: 3, ease: 2.5, due: ago(minutes: 60), repetitions: 2,
                                                   reviews: history([3, 1], hoursAgo: [5]))),
                StudyCard(question: "Когда матрица диагонализируема?",
                          answer: "Когда из её собственных векторов можно составить базис.",
                          progress: learningProgress(step: 1, due: ago(minutes: 3), ease: 2.5,
                                                     reviews: history([2, 1], hoursAgo: [3, 1]))),
                StudyCard(question: "Как связаны след матрицы и сумма собственных значений?",
                          answer: "След равен сумме собственных значений с учётом алгебраической кратности.")
            ]
        )

        let graphs = CardDeck(
            id: UUID(uuidString: "10000000-0000-4000-8000-000000000003")!,
            title: "Графы и деревья",
            topic: "Дискретка",
            noteID: UUID(uuidString: "00000000-0000-4000-8000-000000000003")!,
            cards: [
                StudyCard(question: "Что такое дерево?",
                          answer: "Связный граф без циклов.",
                          progress: reviewProgress(interval: 45, ease: 2.8, due: inDays(20), repetitions: 7,
                                                   reviews: history([40, 50]))),
                StudyCard(question: "Сколько рёбер в дереве на n вершинах?",
                          answer: "Ровно n − 1.",
                          progress: reviewProgress(interval: 7, ease: 2.5, due: ago(minutes: 120), repetitions: 3,
                                                   reviews: history([7, 9]))),
                StudyCard(question: "Что такое эйлеров цикл?",
                          answer: "Цикл, проходящий по каждому ребру графа ровно один раз.",
                          progress: learningProgress(step: 0, due: ago(minutes: 5), ease: 2.5,
                                                     reviews: history(hoursAgo: [4, 2]))),
                StudyCard(question: "Как найти остовное дерево?",
                          answer: "Например, алгоритмом Краскала: добавлять рёбра по возрастанию веса, не создавая циклов."),
                StudyCard(question: "Когда граф называют двудольным?",
                          answer: "Если вершины можно разбить на две части так, что каждое ребро соединяет вершины из разных частей.")
            ]
        )

        let limits = CardDeck(
            id: UUID(uuidString: "10000000-0000-4000-8000-000000000004")!,
            title: "Пределы функций",
            topic: "Матанализ",
            noteID: UUID(uuidString: "00000000-0000-4000-8000-000000000004")!,
            cards: [
                StudyCard(question: "Что такое предел функции в точке?",
                          answer: "Значение, к которому функция стремится при приближении аргумента к точке.",
                          progress: reviewProgress(interval: 2, ease: 2.2, due: ago(minutes: 20), repetitions: 2,
                                                   reviews: history([2, 1], hoursAgo: [6]))),
                StudyCard(question: "Чему равен первый замечательный предел?",
                          answer: "sin x / x → 1 при x → 0.",
                          progress: learningProgress(step: 1, due: ago(minutes: 1), ease: 2.5,
                                                     reviews: history([2, 1], hoursAgo: [3, 1]))),
                StudyCard(question: "Что означает непрерывность функции в точке?",
                          answer: "Предел функции в точке равен её значению в этой точке."),
                StudyCard(question: "Что такое односторонний предел?",
                          answer: "Предел при приближении к точке слева или справа.")
            ]
        )

        return [fourier, eigen, graphs, limits]
    }

    private static func reviewProgress(interval: Double, ease: Double, due: Date, repetitions: Int,
                                       reviews: [Date]) -> CardProgress {
        CardProgress(phase: .review, ease: ease, intervalDays: interval, repetitions: repetitions,
                     lapses: 0, step: 0, due: due, lastReviewed: reviews.max(), answerCount: reviews.count,
                     reviews: reviews)
    }

    private static func learningProgress(step: Int, due: Date, ease: Double, reviews: [Date]) -> CardProgress {
        CardProgress(phase: .learning, ease: ease, intervalDays: 0, repetitions: 0,
                     lapses: 0, step: step, due: due, lastReviewed: reviews.max(), answerCount: reviews.count,
                     reviews: reviews)
    }
    #endif
}
