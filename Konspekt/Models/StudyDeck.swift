import Foundation

/// Набор карточек по одной теме конспекта.
struct CardDeck: Identifiable, Hashable {
    let id: UUID
    var title: String
    var topic: String
    var noteID: UUID?
    var cards: [StudyCard]

    init(id: UUID = UUID(), title: String, topic: String, noteID: UUID? = nil, cards: [StudyCard]) {
        self.id = id
        self.title = title
        self.topic = topic
        self.noteID = noteID
        self.cards = cards
    }
}

struct StudyCard: Identifiable, Hashable {
    let id: UUID
    var question: String
    var answer: String
    var progress: CardProgress

    init(id: UUID = UUID(), question: String, answer: String, progress: CardProgress = CardProgress()) {
        self.id = id
        self.question = question
        self.answer = answer
        self.progress = progress
    }
}

/// Состояние карточки в системе интервальных повторений.
struct CardProgress: Hashable, Codable {
    var phase: CardPhase = .new
    /// Множитель сложности: чем выше, тем быстрее растёт интервал.
    var ease: Double = 2.5
    var intervalDays: Double = 0
    var repetitions: Int = 0
    var lapses: Int = 0
    /// Текущая ступень изучения для новых и повторяемых карточек.
    var step: Int = 0
    var due: Date?
    var lastReviewed: Date?
    var answerCount: Int = 0
    /// Даты ответов — используются для серии занятий и активности за неделю.
    var reviews: [Date] = []
}

enum CardPhase: String, Codable, CaseIterable, Hashable {
    case new
    case learning
    case review
    case relearning

    var isLearning: Bool { self == .learning || self == .relearning }

    var title: String {
        switch self {
        case .new: "Новая"
        case .learning: "Учится"
        case .review: "Повторение"
        case .relearning: "Повторно учится"
        }
    }
}

/// Четырёхступенчатый прогресс карточки для интерфейса.
enum CardLevel: Int, CaseIterable, Hashable {
    case new
    case learning
    case young
    case mature

    var title: String {
        switch self {
        case .new: "Новая"
        case .learning: "Учится"
        case .young: "Закрепляется"
        case .mature: "Выучена"
        }
    }

    func label(for count: Int) -> String {
        switch self {
        case .new: count == 1 ? "Новая" : "Новые"
        case .learning: count == 1 ? "Учится" : "Учатся"
        case .young: count == 1 ? "Закрепляется" : "Закрепляются"
        case .mature: count == 1 ? "Выучена" : "Выучены"
        }
    }

    var progressFraction: Double {
        switch self {
        case .new: 0
        case .learning: 0.33
        case .young: 0.66
        case .mature: 1
        }
    }
}

enum StudyGrade: String, CaseIterable, Identifiable, Hashable {
    case again
    case hard
    case good
    case easy

    var id: String { rawValue }

    var title: String {
        switch self {
        case .again: "Снова"
        case .hard: "Трудно"
        case .good: "Хорошо"
        case .easy: "Легко"
        }
    }
}

extension StudyCard {
    var level: CardLevel {
        switch progress.phase {
        case .new: .new
        case .learning, .relearning: .learning
        case .review: progress.intervalDays >= StudyScheduler.matureIntervalDays ? .mature : .young
        }
    }
}

/// Маршрут к экрану набора карточек.
struct StudyDeckRoute: Hashable {
    let deckID: UUID
}

/// Маршрут к занятию: снимок очереди и подпись, чтобы сессия не зависела от фильтров списка.
struct StudySessionRoute: Hashable {
    let title: String
    let cards: [StudyCard]
}
