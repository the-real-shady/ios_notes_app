import SwiftUI

struct StudyView: View {
    @ObservedObject var study: StudyRepository
    @StateObject private var viewModel = StudyViewModel()

    private var scopedDecks: [CardDeck] { viewModel.scopedDecks(study.decks) }
    private var visibleDecks: [CardDeck] { viewModel.visibleDecks(study.decks) }
    private var overview: StudyOverview { StudyMetrics.overview(decks: scopedDecks) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                if let error = study.openError {
                    Text(error)
                        .font(.footnote)
                        .foregroundStyle(AppStyle.coral)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(14)
                        .surface(16)
                }
                if study.decks.isEmpty {
                    ContentUnavailableView("Пока нет карточек", systemImage: "rectangle.stack",
                                           description: Text("Откройте «Главное» в конспекте и нажмите «Создать карточки»."))
                } else {
                    todayCard
                    search
                    topics
                    deckSection
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 16)
            .padding(.bottom, 24)
        }
        .scrollDismissesKeyboard(.interactively)
        .onChange(of: study.decks) { _, decks in
            if let topic = viewModel.selectedTopic, !decks.contains(where: { $0.topic == topic }) {
                viewModel.selectedTopic = nil
            }
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Учить")
                    .font(AppStyle.heading(34))
                    .foregroundStyle(AppStyle.ink)
                    .accessibilityAddTraits(.isHeader)
            }
            Spacer()
            if overview.streak > 0 {
                HStack(spacing: 5) {
                    Image(systemName: "flame.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(AppStyle.amber)
                    Text(StudyFormat.days(overview.streak))
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(AppStyle.ink)
                        .monospacedDigit()
                }
                .padding(.horizontal, 13)
                .frame(height: 40)
                .background(AppStyle.surface, in: Capsule())
                .overlay(Capsule().stroke(AppStyle.border))
                .accessibilityLabel("Серия занятий: \(StudyFormat.days(overview.streak))")
            }
        }
    }

    private var todayCard: some View {
        let today = overview.todayCount
        return VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .center, spacing: 10) {
                Text(viewModel.scopeTitle.uppercased())
                    .font(.system(size: 10.5, weight: .bold))
                    .tracking(0.9)
                    .foregroundStyle(.white.opacity(0.55))
                    .lineLimit(1)
                Spacer()
                Text("СЕГОДНЯ")
                    .font(.system(size: 10.5, weight: .bold))
                    .tracking(0.9)
                    .foregroundStyle(.white.opacity(0.55))
            }
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("\(today)")
                    .font(.system(size: 52, weight: .bold, design: .serif))
                    .foregroundStyle(.white)
                    .monospacedDigit()
                Text("\(StudyFormat.cardsNoun(today)) на сегодня")
                    .font(.system(size: 14))
                    .foregroundStyle(.white.opacity(0.6))
                    .padding(.bottom, 7)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("На сегодня \(StudyFormat.cards(today))")

            HStack(spacing: 16) {
                darkStat("К повторению", "\(overview.dueCount)")
                darkStat("Новые", "\(overview.newCount)")
            }

            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    Text("Освоено")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.55))
                    Spacer()
                    Text(StudyFormat.percent(overview.learnedFraction))
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.white)
                        .monospacedDigit()
                }
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.14))
                        Capsule()
                            .fill(AppStyle.yellow)
                            .frame(width: max(0, proxy.size.width * overview.learnedFraction))
                    }
                }
                .frame(height: 6)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Освоено \(StudyFormat.percent(overview.learnedFraction))")

            activityStrip

            NavigationLink(value: StudySessionRoute(title: viewModel.scopeTitle, cards: overview.sessionCards)) {
                HStack(spacing: 8) {
                    Image(systemName: today == 0 ? "checkmark.circle.fill" : "play.fill")
                        .font(.system(size: 14, weight: .bold))
                    Text(today == 0 ? "На сегодня всё" : "Учить · \(today)")
                        .font(.system(size: 16, weight: .bold))
                        .monospacedDigit()
                    Spacer()
                    if today > 0 {
                        Image(systemName: "arrow.right")
                            .font(.system(size: 13, weight: .bold))
                    }
                }
                .foregroundStyle(today == 0 ? .white.opacity(0.55) : AppStyle.heroAccentText)
                .padding(.horizontal, 19)
                .frame(maxWidth: .infinity)
                .frame(height: 52)
                .background(today == 0 ? Color.white.opacity(0.12) : AppStyle.yellow, in: Capsule())
            }
            .buttonStyle(.plain)
            .disabled(today == 0)
            .accessibilityLabel(today == 0 ? "На сегодня всё" : "Учить \(StudyFormat.cards(today))")

            if today == 0, !overview.isEmpty,
               let next = StudyMetrics.nextDueDate(cards: scopedDecks.flatMap(\.cards)) {
                Text("Следующее повторение — \(StudyFormat.due(next, at: .now).lowercased())")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.white.opacity(0.55))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(20)
        .background(
            LinearGradient(colors: [AppStyle.heroStart, AppStyle.heroEnd],
                           startPoint: .topLeading, endPoint: .bottomTrailing),
            in: RoundedRectangle(cornerRadius: 26, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .stroke(Color.white.opacity(0.06), lineWidth: 1)
        )
    }

    private func darkStat(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(value)
                .font(.system(size: 19, weight: .bold))
                .foregroundStyle(.white)
                .monospacedDigit()
            Text(title)
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.55))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var activityStrip: some View {
        let maxReviews = max(1, overview.activity.map(\.reviews).max() ?? 1)
        return VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text("Активность за неделю")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.55))
                Spacer()
                if overview.streak > 0 {
                    Text("\(StudyFormat.days(overview.streak)) подряд")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(AppStyle.yellow.opacity(0.9))
                }
            }
            HStack(alignment: .bottom, spacing: 8) {
                ForEach(overview.activity) { day in
                    VStack(spacing: 5) {
                        Spacer(minLength: 0)
                        Capsule()
                            .fill(day.reviews > 0 ? AppStyle.yellow : Color.white.opacity(0.18))
                            .frame(width: 10,
                                   height: day.reviews > 0
                                   ? 7 + 21 * CGFloat(day.reviews) / CGFloat(maxReviews)
                                   : 4)
                        Text(Self.weekday(day.date))
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(Calendar.current.isDateInToday(day.date)
                                             ? .white : .white.opacity(0.4))
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(Self.weekday(day.date)): \(StudyFormat.answers(day.reviews))")
                }
            }
            .frame(height: 44, alignment: .bottom)
        }
    }

    private var search: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(AppStyle.secondary)
            TextField("Поиск по наборам и карточкам", text: $viewModel.query)
                .font(.system(size: 16))
                .submitLabel(.search)
                .accessibilityLabel("Поиск по наборам и карточкам")
            if !viewModel.query.isEmpty {
                Button { viewModel.query = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(AppStyle.secondary)
                }
                .accessibilityLabel("Очистить поиск")
            }
        }
        .padding(.horizontal, 18)
        .frame(height: 49)
        .background(AppStyle.pale, in: Capsule())
    }

    private var topics: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                topicChip("Все темы", isSelected: viewModel.selectedTopic == nil) {
                    viewModel.selectedTopic = nil
                }
                ForEach(viewModel.topics(in: study.decks), id: \.self) { topic in
                    topicChip(topic, isSelected: viewModel.selectedTopic == topic) {
                        viewModel.selectedTopic = topic
                    }
                }
            }
        }
    }

    private func topicChip(_ title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(isSelected ? AppStyle.selectionText : AppStyle.ink)
                .padding(.horizontal, 18)
                .frame(height: 44)
                .background(isSelected ? AppStyle.selectionFill : AppStyle.surface, in: Capsule())
                .overlay(Capsule().stroke(isSelected ? .clear : AppStyle.border))
        }
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }

    @ViewBuilder
    private var deckSection: some View {
        let decks = visibleDecks
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("Наборы")
                    .font(AppStyle.heading(23))
                    .foregroundStyle(AppStyle.ink)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Text(StudyFormat.decks(decks.count))
                    .font(.subheadline)
                    .foregroundStyle(AppStyle.secondary)
            }
            if study.decks.isEmpty {
                ContentUnavailableView("Пока нет наборов", systemImage: "rectangle.stack")
                    .padding(.vertical, 25)
            } else if decks.isEmpty {
                ContentUnavailableView.search(text: viewModel.query)
                    .padding(.vertical, 25)
            } else {
                VStack(spacing: 12) {
                    ForEach(decks) { deck in
                        NavigationLink(value: StudyDeckRoute(deckID: deck.id)) {
                            DeckRow(deck: deck, stats: StudyMetrics.stats(for: deck))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private static func weekday(_ date: Date) -> String {
        let symbols = ["Вс", "Пн", "Вт", "Ср", "Чт", "Пт", "Сб"]
        let index = Calendar.current.component(.weekday, from: date) - 1
        return symbols[max(0, min(symbols.count - 1, index))]
    }
}

private struct DeckRow: View {
    let deck: CardDeck
    let stats: DeckStats

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(deck.topic.uppercased())
                        .font(.system(size: 10, weight: .bold))
                        .tracking(0.7)
                        .foregroundStyle(AppStyle.blue)
                    Text(deck.title)
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(AppStyle.ink)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                ProgressRing(progress: stats.learnedFraction,
                             color: stats.learnedFraction >= 1 ? AppStyle.green : AppStyle.blue)
            }
            HStack(spacing: 9) {
                CountLegend(count: stats.newCount,
                            title: stats.newCount == 1 ? "новая" : "новых",
                            color: CardLevel.new.color)
                CountLegend(count: stats.learningCount,
                            title: stats.learningCount == 1 ? "учится" : "учатся",
                            color: CardLevel.learning.color)
                CountLegend(count: stats.dueCount, title: "к повторению", color: AppStyle.coral)
            }
            SegmentedProgressBar(stats: stats)
                .padding(.top, 2)
        }
        .padding(16)
        .surface(22)
        .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(deck.title), \(deck.topic), \(StudyFormat.cards(stats.total)), \(stats.dueCount) к повторению, освоено \(StudyFormat.percent(stats.learnedFraction))")
    }
}
