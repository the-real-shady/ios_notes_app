import Foundation

struct DeckStats: Hashable {
    var newCount = 0
    var learningCount = 0
    var youngCount = 0
    var matureCount = 0
    var reviewDueCount = 0
    var learningDueCount = 0

    var total: Int { newCount + learningCount + youngCount + matureCount }
    var learnedCount: Int { youngCount + matureCount }
    var learnedFraction: Double { total == 0 ? 0 : Double(learnedCount) / Double(total) }
    var dueCount: Int { reviewDueCount + learningDueCount }

    init(cards: [StudyCard] = [], at now: Date = .now) {
        for card in cards {
            switch card.level {
            case .new: newCount += 1
            case .learning: learningCount += 1
            case .young: youngCount += 1
            case .mature: matureCount += 1
            }
            guard card.progress.phase != .new, let due = card.progress.due, due <= now else { continue }
            if card.progress.phase.isLearning {
                learningDueCount += 1
            } else {
                reviewDueCount += 1
            }
        }
    }
}

struct StudyActivityDay: Identifiable, Hashable {
    let date: Date
    let reviews: Int
    var id: Date { date }
}

struct StudyOverview {
    let deckCount: Int
    let totalCards: Int
    let newCount: Int
    let learningCount: Int
    let dueCount: Int
    let learnedCount: Int
    let matureCount: Int
    let sessionCards: [StudyCard]
    let streak: Int
    let activity: [StudyActivityDay]

    var learnedFraction: Double {
        totalCards == 0 ? 0 : Double(learnedCount) / Double(totalCards)
    }

    var todayCount: Int { sessionCards.count }
    var isEmpty: Bool { totalCards == 0 }
}

enum StudyMetrics {
    static func stats(for deck: CardDeck, at now: Date = .now) -> DeckStats {
        stats(for: deck.cards, at: now)
    }

    static func stats(for cards: [StudyCard], at now: Date = .now) -> DeckStats {
        DeckStats(cards: cards, at: now)
    }

    /// Очередь занятия: просроченные и подошедшие карточки, затем новые.
    static func queue(cards: [StudyCard], at now: Date = .now) -> [StudyCard] {
        let due = cards.filter { card in
            card.progress.phase != .new && (card.progress.due ?? .distantPast) <= now
        }
        let fresh = cards.filter { $0.progress.phase == .new }
        let ordered = due.sorted { lhs, rhs in
            (lhs.progress.due ?? .distantPast) < (rhs.progress.due ?? .distantPast)
        }
        return ordered + fresh
    }

    static func queue(for deck: CardDeck, at now: Date = .now) -> [StudyCard] {
        queue(cards: deck.cards, at: now)
    }

    static func overview(decks: [CardDeck], at now: Date = .now, calendar: Calendar = .current) -> StudyOverview {
        let cards = decks.flatMap(\.cards)
        let stats = DeckStats(cards: cards, at: now)
        return StudyOverview(
            deckCount: decks.count,
            totalCards: stats.total,
            newCount: stats.newCount,
            learningCount: stats.learningCount,
            dueCount: stats.dueCount,
            learnedCount: stats.learnedCount,
            matureCount: stats.matureCount,
            sessionCards: queue(cards: cards, at: now),
            streak: streak(cards: cards, at: now, calendar: calendar),
            activity: activity(cards: cards, days: 7, at: now, calendar: calendar)
        )
    }

    static func nextDueDate(cards: [StudyCard], after now: Date = .now) -> Date? {
        cards.compactMap(\.progress.due).filter { $0 > now }.min()
    }

    /// Дни подряд, в которые были ответы. Сегодняшний день ещё можно «догнать» —
    /// серия не обнуляется, пока не закончился сегодняшний день.
    static func streak(cards: [StudyCard], at now: Date, calendar: Calendar = .current) -> Int {
        let reviewDays = Set(cards.flatMap(\.progress.reviews).map { calendar.startOfDay(for: $0) })
        guard !reviewDays.isEmpty else { return 0 }
        let today = calendar.startOfDay(for: now)
        var cursor = today
        if !reviewDays.contains(today) {
            guard let yesterday = calendar.date(byAdding: .day, value: -1, to: today) else { return 0 }
            cursor = yesterday
        }
        var count = 0
        while reviewDays.contains(cursor) {
            count += 1
            guard let previous = calendar.date(byAdding: .day, value: -1, to: cursor) else { break }
            cursor = previous
        }
        return count
    }

    static func activity(cards: [StudyCard], days: Int, at now: Date,
                         calendar: Calendar = .current) -> [StudyActivityDay] {
        guard days > 0 else { return [] }
        let reviews = cards.flatMap(\.progress.reviews)
        let today = calendar.startOfDay(for: now)
        return (0..<days).reversed().compactMap { offset in
            guard let date = calendar.date(byAdding: .day, value: -offset, to: today) else { return nil }
            let count = reviews.filter { calendar.isDate($0, inSameDayAs: date) }.count
            return StudyActivityDay(date: date, reviews: count)
        }
    }
}
