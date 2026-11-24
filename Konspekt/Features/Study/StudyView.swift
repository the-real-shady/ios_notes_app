import SwiftUI

struct StudyView: View {
    @ObservedObject var repository: MockNotesRepository
    @StateObject private var viewModel = StudyViewModel()

    private var cards: [StudyCard] {
        guard let note = repository.notes.first(where: { $0.title == "Ряды Фурье" }) else { return [] }
        return [StudyCard(question: "Что описывает ряд Фурье?", answer: "Представление периодической функции как суммы тригонометрических функций.", noteID: note.id),
                StudyCard(question: "К чему сходится ряд в точке разрыва?", answer: "К среднему односторонних пределов при выполнении необходимых условий.", noteID: note.id),
                StudyCard(question: "Что связывает равенство Парсеваля?", answer: "Сумму квадратов коэффициентов ряда и интеграл от квадрата функции.", noteID: note.id)]
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Учить").font(AppStyle.heading(34)).foregroundStyle(AppStyle.ink)
                if !cards.isEmpty {
                    Text("ПРИМЕР КАРТОЧЕК").font(.system(size: 11, weight: .bold)).foregroundStyle(AppStyle.blue).padding(.top, 15)
                    Button { viewModel.isRevealed.toggle() } label: {
                        VStack(alignment: .leading, spacing: 22) {
                            HStack {
                                Text("Ряды Фурье").font(.subheadline.weight(.semibold)).foregroundStyle(AppStyle.blue)
                                Spacer()
                                Text("\(viewModel.index + 1) / \(cards.count)").font(.subheadline).foregroundStyle(AppStyle.secondary)
                            }
                            Spacer(minLength: 15)
                            Text(viewModel.isRevealed ? cards[viewModel.index].answer : cards[viewModel.index].question)
                                .font(AppStyle.heading(25)).foregroundStyle(AppStyle.ink).multilineTextAlignment(.leading)
                            Spacer(minLength: 15)
                        }.padding(23).frame(maxWidth: .infinity, minHeight: 270, alignment: .leading).surface(24)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint(viewModel.isRevealed ? "Скрыть ответ" : "Показать ответ")
                    Button { viewModel.next(count: cards.count) } label: {
                        Text("Следующая карточка").font(.system(size: 15, weight: .bold)).foregroundStyle(.white)
                            .frame(maxWidth: .infinity).frame(height: 52).background(AppStyle.blue, in: Capsule())
                    }
                } else {
                    ContentUnavailableView("Пока нет карточек", systemImage: "rectangle.on.rectangle")
                }
            }.padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 20)
        }
    }
}
