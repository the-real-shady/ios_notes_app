import SwiftUI

struct AskView: View {
    @ObservedObject var repository: MockNotesRepository
    var noteID: UUID? = nil
    var isPresentedAsSheet = false
    @StateObject private var viewModel = AskViewModel()
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Спросить").font(AppStyle.heading(34)).foregroundStyle(AppStyle.ink)
                    Text(noteID.flatMap { repository.note(id: $0)?.title } ?? "По вашим конспектам")
                        .font(.subheadline).foregroundStyle(AppStyle.secondary)
                }
                Spacer()
                if isPresentedAsSheet { CircleIconButton(symbol: "xmark", label: "Закрыть") { dismiss() } }
            }.padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 18)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Label("Демонстрационный режим", systemImage: "sparkles")
                        .font(.system(size: 13, weight: .semibold)).foregroundStyle(AppStyle.blue)
                        .padding(.horizontal, 13).padding(.vertical, 9).background(AppStyle.paleBlue, in: Capsule())
                    if viewModel.messages.isEmpty {
                        Text("Что хотите узнать?").font(AppStyle.heading(24)).padding(.top, 20)
                        Text("Задайте вопрос по материалам. Ответы пока примерные и не используют ИИ.")
                            .font(.system(size: 16)).foregroundStyle(AppStyle.secondary).lineSpacing(3)
                        ForEach(["Объясни главную идею", "Что повторить перед занятием?"], id: \.self) { prompt in
                            Button(prompt) { viewModel.question = prompt; viewModel.send() }
                                .font(.system(size: 14, weight: .medium)).foregroundStyle(AppStyle.ink)
                                .padding(14).frame(maxWidth: .infinity, alignment: .leading).surface(16)
                        }.padding(.top, 4)
                    } else {
                        ForEach(viewModel.messages) { message in
                            HStack {
                                if message.isUser { Spacer(minLength: 40) }
                                Text(message.text).font(.system(size: 15)).lineSpacing(3).padding(15)
                                    .foregroundStyle(message.isUser ? .white : AppStyle.ink)
                                    .background(message.isUser ? AppStyle.blue : .white, in: RoundedRectangle(cornerRadius: 18))
                                if !message.isUser { Spacer(minLength: 30) }
                            }
                        }
                    }
                }.padding(.horizontal, 20).padding(.bottom, 15)
            }
            HStack(alignment: .bottom, spacing: 10) {
                TextField("Ваш вопрос", text: $viewModel.question, axis: .vertical)
                    .lineLimit(1...4).padding(14).background(.white, in: RoundedRectangle(cornerRadius: 18))
                    .overlay(RoundedRectangle(cornerRadius: 18).stroke(AppStyle.border))
                Button { viewModel.send() } label: {
                    Image(systemName: "arrow.up").fontWeight(.bold).foregroundStyle(.white)
                        .frame(width: 48, height: 48).background(AppStyle.blue, in: Circle())
                }.disabled(viewModel.question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .opacity(viewModel.question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.4 : 1)
                    .accessibilityLabel("Отправить вопрос")
            }.padding(.horizontal, 20).padding(.vertical, 10)
        }.background(AppStyle.background.ignoresSafeArea())
    }
}
