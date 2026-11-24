import Foundation

struct ChatMessage: Identifiable {
    let id = UUID()
    let text: String
    let isUser: Bool
}

@MainActor
final class AskViewModel: ObservableObject {
    @Published var question = ""
    @Published private(set) var messages: [ChatMessage] = []

    func send() {
        let cleaned = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }
        messages.append(ChatMessage(text: cleaned, isUser: true))
        messages.append(ChatMessage(text: "Это демонстрационный ответ. Позже здесь появится ответ по вашим конспектам со ссылкой на источник.", isUser: false))
        question = ""
    }
}
