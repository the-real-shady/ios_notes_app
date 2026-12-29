import SwiftUI

struct StudySessionView: View {
    let route: StudySessionRoute
    @ObservedObject var repository: StudyRepository
    @StateObject private var viewModel: StudySessionViewModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var didRunDebugActions = false

    init(route: StudySessionRoute, repository: StudyRepository) {
        self.route = route
        self.repository = repository
        _viewModel = StateObject(wrappedValue: StudySessionViewModel(
            title: route.title,
            cards: route.cards,
            answer: { id, grade, date in repository.answer(cardID: id, grade: grade, at: date) }
        ))
    }

    var body: some View {
        Group {
            if viewModel.finished {
                summary
            } else {
                session
            }
        }
        .background(AppStyle.background.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .alert("Не удалось сохранить ответ", isPresented: $viewModel.saveFailed) {
            Button("Закрыть", role: .cancel) {}
        } message: {
            Text("Карточка осталась открытой. Попробуйте поставить оценку ещё раз.")
        }
        #if DEBUG
        .onAppear(perform: runDebugActions)
        #endif
    }

    private var session: some View {
        VStack(spacing: 0) {
            header
            progressBar
            if let due = viewModel.nextDue {
                Spacer()
                VStack(spacing: 8) {
                    Text("Следующее повторение через")
                    Text(due, style: .timer).monospacedDigit().multilineTextAlignment(.center)
                }
                .foregroundStyle(AppStyle.secondary)
                .padding()
                .task(id: due) {
                    while !Task.isCancelled {
                        let delay = due.timeIntervalSinceNow
                        if delay <= 0 { break }
                        do { try await Task.sleep(for: .seconds(delay)) }
                        catch { return }
                    }
                    if !Task.isCancelled { viewModel.resumeIfDue() }
                }
                Spacer()
            } else {
                GeometryReader { proxy in
                    ScrollView {
                        if let card = viewModel.current {
                            VStack(spacing: 14) {
                                LevelBadge(level: card.level)
                                questionCard(card)
                                meta(card)
                            }
                            .padding(.horizontal, 20)
                            .padding(.vertical, 16)
                            .frame(maxWidth: .infinity, minHeight: proxy.size.height, alignment: .center)
                        }
                    }
                    .id(viewModel.current?.id)
                }
                actions
            }
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            CircleIconButton(symbol: "xmark", label: "Закрыть занятие") { dismiss() }
            VStack(spacing: 2) {
                Text(viewModel.title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(AppStyle.ink)
                    .lineLimit(1)
                Text("\(viewModel.position) из \(viewModel.initialTotal)")
                    .font(.system(size: 11))
                    .foregroundStyle(AppStyle.secondary)
                    .monospacedDigit()
            }
            .frame(maxWidth: .infinity)
            Color.clear.frame(width: 46, height: 46)
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
    }

    private var progressBar: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(AppStyle.pale)
                Capsule()
                    .fill(AppStyle.blue)
                    .frame(width: proxy.size.width * viewModel.progress)
            }
        }
        .frame(height: 5)
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .animation(.snappy(duration: 0.25), value: viewModel.progress)
        .accessibilityElement()
        .accessibilityLabel("Пройдено \(viewModel.completed) из \(viewModel.initialTotal)")
    }

    private func questionCard(_ card: StudyCard) -> some View {
        Button {
            withAnimation(.snappy(duration: 0.25)) { viewModel.reveal() }
        } label: {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text("ВОПРОС")
                        .font(.system(size: 10, weight: .bold))
                        .tracking(1)
                        .foregroundStyle(AppStyle.secondary)
                    Spacer()
                    if viewModel.isRevealed {
                        Text("ОТВЕТ")
                            .font(.system(size: 10, weight: .bold))
                            .tracking(1)
                            .foregroundStyle(AppStyle.blue)
                    } else {
                        Image(systemName: "hand.tap")
                            .font(.system(size: 12))
                            .foregroundStyle(AppStyle.secondary)
                    }
                }
                MathText(source: card.question, size: 23)
                    .font(.system(size: 24, weight: .semibold, design: .serif))
                    .foregroundStyle(AppStyle.ink)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if viewModel.isRevealed {
                    Divider()
                    MathText(source: card.answer, size: 18)
                        .font(.system(size: 18))
                        .foregroundStyle(AppStyle.ink)
                        .lineSpacing(4)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                } else {
                    Spacer(minLength: 44)
                    Text("Нажмите на карточку, чтобы увидеть ответ")
                        .font(.system(size: 12))
                        .foregroundStyle(AppStyle.secondary)
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, minHeight: viewModel.isRevealed ? nil : 320, alignment: .topLeading)
            .surface(26)
        }
        .buttonStyle(.plain)
        .accessibilityHint(viewModel.isRevealed ? "Ответ показан" : "Показать ответ")
    }

    private func meta(_ card: StudyCard) -> some View {
        HStack(spacing: 12) {
            Text("Повторений: \(card.progress.answerCount)")
            if card.progress.phase == .review {
                Text("Интервал: \(StudyFormat.interval(card.progress.intervalDays * 86_400))")
            }
            Spacer()
            LevelTrack(level: card.level)
        }
        .font(.system(size: 11))
        .foregroundStyle(AppStyle.secondary)
        .padding(.horizontal, 4)
    }

    @ViewBuilder
    private var actions: some View {
        VStack(spacing: 10) {
            if viewModel.isRevealed {
                HStack(spacing: 8) {
                    ForEach(StudyGrade.allCases) { grade in
                        gradeButton(grade)
                    }
                }
            } else {
                Button {
                    withAnimation(.snappy(duration: 0.25)) { viewModel.reveal() }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "eye.fill")
                            .font(.system(size: 14, weight: .bold))
                        Text("Показать ответ")
                            .font(.system(size: 16, weight: .bold))
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 54)
                    .background(AppStyle.solidBlue, in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 10)
        .background(AppStyle.background)
    }

    private func gradeButton(_ grade: StudyGrade) -> some View {
        Button {
            if reduceMotion {
                viewModel.grade(grade)
            } else {
                withAnimation(.snappy(duration: 0.22)) { viewModel.grade(grade) }
            }
        } label: {
            VStack(spacing: 3) {
                Text(grade.title)
                    .font(.system(size: 13, weight: .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text(viewModel.preview(grade))
                    .font(.system(size: 10, weight: .semibold))
                    .monospacedDigit()
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .frame(height: 58)
            .background(grade.color, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(grade.title), следующий повтор: \(viewModel.preview(grade))")
    }

    private var summary: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(spacing: 18) {
                ZStack {
                    Circle().fill(AppStyle.paleBlue).frame(width: 92, height: 92)
                    Image(systemName: "checkmark")
                        .font(.system(size: 38, weight: .bold))
                        .foregroundStyle(AppStyle.blue)
                }
                .padding(.top, 24)
                VStack(spacing: 5) {
                    Text("Набор пройден")
                        .font(AppStyle.heading(30))
                        .foregroundStyle(AppStyle.ink)
                        .multilineTextAlignment(.center)
                    Text(viewModel.title)
                        .font(.system(size: 14))
                        .foregroundStyle(AppStyle.secondary)
                        .multilineTextAlignment(.center)
                }
                HStack(spacing: 14) {
                    StudyStatTile(value: "\(viewModel.answers)", title: StudyFormat.answersNoun(viewModel.answers))
                    StudyStatTile(value: "\(viewModel.initialTotal)", title: StudyFormat.cardsNoun(viewModel.initialTotal))
                    StudyStatTile(value: StudyFormat.duration(viewModel.elapsed), title: "время")
                }
                .padding(18)
                .surface(22)
                VStack(spacing: 0) {
                    ForEach(Array(StudyGrade.allCases.enumerated()), id: \.element.id) { index, grade in
                        if index > 0 { Divider() }
                        HStack(spacing: 10) {
                            Circle().fill(grade.color).frame(width: 8, height: 8)
                            Text(grade.title)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(AppStyle.ink)
                            Spacer()
                            Text("\(viewModel.gradeCount(grade))")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(AppStyle.ink)
                                .monospacedDigit()
                        }
                        .padding(.vertical, 12)
                    }
                }
                .padding(.horizontal, 18)
                .surface(22)
                if viewModel.graduated > 0 {
                    Text("Впервые выучено: \(viewModel.graduated)")
                        .font(.system(size: 12))
                        .foregroundStyle(AppStyle.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                VStack(spacing: 10) {
                    Button { dismiss() } label: {
                        Text("Готово")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 54)
                            .background(AppStyle.solidBlue, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    Text("Прогресс сохранён — новые интервалы появятся в наборе.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(AppStyle.secondary)
                        .multilineTextAlignment(.center)
                }
            }
                .padding(.horizontal, 20)
                .padding(.vertical, 20)
                .frame(maxWidth: .infinity, minHeight: proxy.size.height, alignment: .center)
            }
            .scrollIndicators(.hidden)
        }
    }

    #if DEBUG
    private func runDebugActions() {
        guard !didRunDebugActions else { return }
        didRunDebugActions = true
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("--study-reveal") {
            viewModel.reveal()
        }
        guard arguments.contains("--study-autoplay") else { return }
        Task { @MainActor in
            for _ in 0..<40 where !viewModel.finished {
                if !viewModel.isRevealed { viewModel.reveal() }
                try? await Task.sleep(for: .milliseconds(140))
                viewModel.grade(.good)
                try? await Task.sleep(for: .milliseconds(140))
            }
        }
    }
    #endif
}
