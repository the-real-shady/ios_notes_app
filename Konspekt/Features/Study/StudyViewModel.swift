import Foundation

@MainActor
final class StudyViewModel: ObservableObject {
    @Published var query = ""
    @Published var selectedTopic: String?

    var scopeTitle: String { selectedTopic ?? "Все темы" }

    func topics(in decks: [CardDeck]) -> [String] {
        decks.reduce(into: [String]()) { topics, deck in
            if !topics.contains(deck.topic) { topics.append(deck.topic) }
        }
    }

    /// Наборы выбранной темы — тема фильтрует и статистику «Сегодня».
    func scopedDecks(_ decks: [CardDeck]) -> [CardDeck] {
        guard let selectedTopic else { return decks }
        return decks.filter { $0.topic == selectedTopic }
    }

    func visibleDecks(_ decks: [CardDeck]) -> [CardDeck] {
        let search = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return scopedDecks(decks).filter { deck in
            guard !search.isEmpty else { return true }
            return [deck.title, deck.topic].contains { $0.localizedCaseInsensitiveContains(search) }
                || deck.cards.contains { card in
                    card.question.localizedCaseInsensitiveContains(search)
                        || card.answer.localizedCaseInsensitiveContains(search)
                }
        }
    }

    func overview(in decks: [CardDeck], at now: Date = .now) -> StudyOverview {
        StudyMetrics.overview(decks: scopedDecks(decks), at: now)
    }
}
