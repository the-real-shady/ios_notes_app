import Foundation

/// Русские склонения и компактные подписи для интерфейса карточек.
enum StudyFormat {
    static func noun(_ count: Int, _ one: String, _ few: String, _ many: String) -> String {
        let value = abs(count) % 100
        let last = value % 10
        if (11...14).contains(value) { return many }
        if last == 1 { return one }
        if (2...4).contains(last) { return few }
        return many
    }

    static func plural(_ count: Int, _ one: String, _ few: String, _ many: String) -> String {
        "\(count) \(noun(count, one, few, many))"
    }

    static func cards(_ count: Int) -> String { plural(count, "карточка", "карточки", "карточек") }
    static func decks(_ count: Int) -> String { plural(count, "набор", "набора", "наборов") }
    static func days(_ count: Int) -> String { plural(count, "день", "дня", "дней") }
    static func answers(_ count: Int) -> String { plural(count, "ответ", "ответа", "ответов") }
    static func cardsNoun(_ count: Int) -> String { noun(count, "карточка", "карточки", "карточек") }
    static func answersNoun(_ count: Int) -> String { noun(count, "ответ", "ответа", "ответов") }

    static func percent(_ fraction: Double) -> String {
        "\(Int((min(max(fraction, 0), 1) * 100).rounded()))%"
    }

    static func interval(_ seconds: TimeInterval) -> String {
        let minutes = max(1, Int((seconds / 60).rounded()))
        if minutes < 60 { return "\(minutes) мин" }
        let hours = max(1, Int((seconds / 3_600).rounded()))
        if hours < 24 { return "\(hours) ч" }
        let days = max(1, Int((seconds / 86_400).rounded()))
        if days < 31 { return "\(days) дн" }
        let months = max(1, Int((Double(days) / 30.44).rounded()))
        if months < 12 { return "\(months) мес" }
        return "\(max(1, Int((Double(days) / 365.25).rounded()))) г"
    }

    static func due(_ date: Date?, at now: Date, calendar: Calendar = .current) -> String {
        guard let date else { return "Без повторения" }
        let delta = date.timeIntervalSince(now)
        if date <= now {
            let overdue = calendar.dateComponents([.day], from: calendar.startOfDay(for: date),
                                                  to: calendar.startOfDay(for: now)).day ?? 0
            return overdue <= 0 ? "Пора повторить" : "Просрочено на \(days(overdue))"
        }
        if delta < 3_600 {
            return "Через \(max(1, Int((delta / 60).rounded()))) мин"
        }
        let daysAhead = calendar.dateComponents([.day], from: calendar.startOfDay(for: now),
                                                to: calendar.startOfDay(for: date)).day ?? 0
        switch daysAhead {
        case 0: return "Сегодня"
        case 1: return "Завтра"
        case 2...6: return "Через \(daysAhead) дн."
        default:
            return date.formatted(.dateTime.day().month(.abbreviated).locale(Locale(identifier: "ru_RU")))
        }
    }

    static func duration(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded()))
        let minutes = total / 60
        let remainder = total % 60
        return minutes == 0 ? "\(remainder) с" : "\(minutes) мин \(remainder) с"
    }

    static func ease(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(2)).locale(Locale(identifier: "ru_RU")))
    }
}
