import SwiftUI

struct DeckDetailView: View {
    let deckID: UUID
    @ObservedObject var repository: StudyRepository
    @Environment(\.dismiss) private var dismiss
    @State private var confirmDelete = false
    @State private var deleteFailed = false
    @State private var filter: CardFilter = .all
    @State private var expandedCardID: UUID?

    private enum CardFilter: String, CaseIterable, Identifiable {
        case all = "Все"
        case due = "К повторению"
        case fresh = "Новые"
        case learned = "Выучено"

        var id: String { rawValue }
    }

    var body: some View {
        Group {
            if let deck = repository.deck(id: deckID) {
                content(deck)
            } else {
                ContentUnavailableView("Набор не найден", systemImage: "rectangle.stack.badge.minus")
            }
        }
        .background(AppStyle.background.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .safeAreaInset(edge: .top, spacing: 0) {
            topBar.padding(.horizontal, 20).padding(.vertical, 6).background(AppStyle.background)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if let deck = repository.deck(id: deckID) {
                footer(deck)
            }
        }
    }

    private func content(_ deck: CardDeck) -> some View {
        let stats = StudyMetrics.stats(for: deck)
        let cards = filteredCards(deck)
        return ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                heading(deck, stats: stats)
                statsCard(stats)
                filters(deck)
                cardList(cards)
            }
            .padding(.horizontal, 20)
            .padding(.top, 10)
            .padding(.bottom, 24)
        }
    }

    private var topBar: some View {
        HStack {
            CircleIconButton(symbol: "chevron.left", label: "Назад") { dismiss() }
            Spacer()
            CircleIconButton(symbol: "trash", label: "Удалить набор") { confirmDelete = true }
                .confirmationDialog("Удалить набор карточек?", isPresented: $confirmDelete, titleVisibility: .visible) {
                    Button("Удалить набор", role: .destructive) {
                        do {
                            try repository.delete(deckID)
                            dismiss()
                        } catch { deleteFailed = true }
                    }
                } message: { Text("Карточки и история повторений будут удалены. Конспект останется в библиотеке.") }
                .alert("Не удалось удалить набор", isPresented: $deleteFailed) { Button("Закрыть", role: .cancel) {} }
        }
    }

    private func heading(_ deck: CardDeck, stats: DeckStats) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(deck.topic.uppercased())
                .font(.system(size: 11, weight: .bold))
                .tracking(0.8)
                .foregroundStyle(AppStyle.blue)
            Text(deck.title)
                .font(AppStyle.heading(32))
                .foregroundStyle(AppStyle.ink)
                .fixedSize(horizontal: false, vertical: true)
            Text(stats.dueCount == 0
                 ? StudyFormat.cards(stats.total)
                 : "\(StudyFormat.cards(stats.total)) · \(stats.dueCount) к повторению")
                .font(.system(size: 13))
                .foregroundStyle(AppStyle.secondary)
        }
    }

    private func statsCard(_ stats: DeckStats) -> some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Освоено")
                        .font(.system(size: 11, weight: .bold))
                        .tracking(0.6)
                        .foregroundStyle(AppStyle.secondary)
                    Text("\(stats.learnedCount) из \(stats.total)")
                        .font(AppStyle.heading(36))
                        .foregroundStyle(AppStyle.ink)
                        .monospacedDigit()
                }
                Spacer()
                ProgressRing(progress: stats.learnedFraction,
                             color: stats.learnedFraction >= 1 ? AppStyle.green : AppStyle.blue,
                             size: 64, lineWidth: 6)
            }
            SegmentedProgressBar(stats: stats, height: 8)
            HStack(spacing: 4) {
                ForEach(CardLevel.allCases, id: \.self) { level in
                    let amount = count(level, in: stats)
                    VStack(spacing: 4) {
                        Text("\(amount)")
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(level.color)
                            .monospacedDigit()
                        Text(level.label(for: amount))
                            .font(.system(size: 10))
                            .foregroundStyle(AppStyle.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .padding(18)
        .surface(24)
    }

    private func filters(_ deck: CardDeck) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(CardFilter.allCases) { item in
                    let isSelected = filter == item
                    Button {
                        withAnimation(.snappy(duration: 0.2)) { filter = item }
                    } label: {
                        HStack(spacing: 5) {
                            Text(item.rawValue)
                            Text("\(count(item, in: deck))")
                                .opacity(0.55)
                                .monospacedDigit()
                        }
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(isSelected ? AppStyle.selectionText : AppStyle.ink)
                        .padding(.horizontal, 14)
                        .frame(height: 38)
                        .background(isSelected ? AppStyle.selectionFill : AppStyle.surface, in: Capsule())
                        .overlay(Capsule().stroke(isSelected ? .clear : AppStyle.border))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isSelected ? [.isSelected] : [])
                }
            }
        }
    }

    private func cardList(_ cards: [StudyCard]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("Карточки")
                    .font(AppStyle.heading(22))
                    .foregroundStyle(AppStyle.ink)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Text("\(cards.count)")
                    .font(.subheadline)
                    .foregroundStyle(AppStyle.secondary)
                    .monospacedDigit()
            }
            if cards.isEmpty {
                ContentUnavailableView("Здесь пока пусто", systemImage: "checkmark.circle",
                                       description: Text("В этом фильтре нет карточек."))
                    .padding(.vertical, 20)
            } else {
                VStack(spacing: 10) {
                    ForEach(cards) { card in
                        cardRow(card)
                    }
                }
            }
        }
        .padding(.top, 2)
    }

    private func cardRow(_ card: StudyCard) -> some View {
        let expanded = expandedCardID == card.id
        return Button {
            withAnimation(.snappy(duration: 0.22)) {
                expandedCardID = expanded ? nil : card.id
            }
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    LevelBadge(level: card.level)
                    Spacer()
                    Text(dueText(card))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(dueColor(card))
                        .monospacedDigit()
                }
                MathText(source: card.question, size: 16)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(AppStyle.ink)
                    .multilineTextAlignment(.leading)
                    .lineLimit(expanded ? nil : 2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if expanded {
                    Divider().padding(.vertical, 1)
                    MathText(source: card.answer, size: 15)
                        .font(.system(size: 14))
                        .foregroundStyle(AppStyle.ink.opacity(0.82))
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    HStack(spacing: 12) {
                        Text("Ответов: \(card.progress.answerCount)")
                        if card.progress.phase == .review {
                            Text("Интервал: \(StudyFormat.interval(card.progress.intervalDays * 86_400))")
                        }
                        Text("Легкость: \(StudyFormat.ease(card.progress.ease))")
                    }
                    .font(.system(size: 10.5))
                    .foregroundStyle(AppStyle.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                HStack(spacing: 8) {
                    LevelTrack(level: card.level)
                    Spacer()
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(AppStyle.secondary)
                }
            }
            .padding(15)
            .frame(maxWidth: .infinity, alignment: .leading)
            .surface(18)
        }
        .buttonStyle(.plain)
        .accessibilityHint(expanded ? "Скрыть ответ" : "Показать ответ")
    }

    private func footer(_ deck: CardDeck) -> some View {
        let queue = StudyMetrics.queue(for: deck, at: .now)
        return VStack(spacing: 8) {
            Divider()
            VStack(spacing: 8) {
                if queue.isEmpty, let next = StudyMetrics.nextDueDate(cards: deck.cards) {
                    Text("Следующее повторение — \(StudyFormat.due(next, at: .now).lowercased())")
                        .font(.system(size: 11.5))
                        .foregroundStyle(AppStyle.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                NavigationLink(value: StudySessionRoute(title: deck.title, cards: queue)) {
                    HStack(spacing: 8) {
                        Image(systemName: queue.isEmpty ? "checkmark.circle" : "play.fill")
                            .font(.system(size: 14, weight: .bold))
                        Text(queue.isEmpty ? "На сегодня всё" : "Учить \(StudyFormat.cards(queue.count))")
                            .font(.system(size: 16, weight: .bold))
                        Spacer()
                    }
                    .foregroundStyle(queue.isEmpty ? AppStyle.secondary : .white)
                    .padding(.horizontal, 20)
                    .frame(maxWidth: .infinity)
                    .frame(height: 54)
                    .background(queue.isEmpty ? AppStyle.pale : AppStyle.solidBlue, in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(queue.isEmpty)
            }
            .padding(.horizontal, 20)
            .padding(.top, 10)
            .padding(.bottom, 8)
            .background(AppStyle.background)
        }
    }

    private func filteredCards(_ deck: CardDeck) -> [StudyCard] {
        switch filter {
        case .all:
            deck.cards
        case .due:
            deck.cards.filter { card in
                card.progress.phase != .new && (card.progress.due ?? .distantPast) <= .now
            }
        case .fresh:
            deck.cards.filter { $0.progress.phase == .new }
        case .learned:
            deck.cards.filter { $0.level == .mature }
        }
    }

    private func count(_ filter: CardFilter, in deck: CardDeck) -> Int {
        switch filter {
        case .all: deck.cards.count
        case .due:
            deck.cards.filter { card in
                card.progress.phase != .new && (card.progress.due ?? .distantPast) <= .now
            }.count
        case .fresh: deck.cards.filter { $0.progress.phase == .new }.count
        case .learned: deck.cards.filter { $0.level == .mature }.count
        }
    }

    private func count(_ level: CardLevel, in stats: DeckStats) -> Int {
        switch level {
        case .new: stats.newCount
        case .learning: stats.learningCount
        case .young: stats.youngCount
        case .mature: stats.matureCount
        }
    }

    private func dueText(_ card: StudyCard) -> String {
        guard card.progress.phase != .new else { return "Ещё не учили" }
        return StudyFormat.due(card.progress.due, at: .now)
    }

    private func dueColor(_ card: StudyCard) -> Color {
        guard card.progress.phase != .new, let due = card.progress.due else { return AppStyle.secondary }
        return due <= .now ? AppStyle.coral : AppStyle.secondary
    }
}
