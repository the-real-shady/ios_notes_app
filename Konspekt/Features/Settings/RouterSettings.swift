import SwiftUI

struct RouterSettings: View {
    @AppStorage("cloudScan") private var enabled = false
    @State private var saved = RouterKey.read() != nil
    @State private var managing = false
    @State private var confirmRemoval = false
    @State private var draft = ""
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if saved {
                Toggle(isOn: $enabled) {
                    Label("Обработка в облаке", systemImage: "cloud").font(.headline)
                }
            } else {
                Label("Обработка в облаке", systemImage: "cloud").font(.headline)
            }
            Text("Фото отправляются в Google через OpenRouter. Оплата списывается со счёта OpenRouter за каждую страницу.")
                .font(.subheadline).foregroundStyle(AppStyle.secondary)
            if saved {
                DisclosureGroup("Ключ OpenRouter", isExpanded: $managing) {
                    keyEditor.padding(.top, 12)
                }
                .onChange(of: managing) { _, open in
                    if !open { draft = ""; error = nil }
                }
            } else {
                keyEditor
            }
        }.padding(16).surface(22)
    }

    private var keyEditor: some View {
        VStack(alignment: .leading, spacing: 12) {
            SecureField(saved ? "Новый ключ" : "Ключ OpenRouter", text: $draft)
                .textInputAutocapitalization(.never).autocorrectionDisabled().textFieldStyle(.roundedBorder)
            HStack {
                Button(saved ? "Заменить" : "Подключить") { update(draft) }
                    .disabled(draft.isEmpty)
                Spacer()
                if saved {
                    Button("Удалить ключ", role: .destructive) { confirmRemoval = true }
                        .confirmationDialog("Удалить ключ с устройства?", isPresented: $confirmRemoval, titleVisibility: .visible) {
                            Button("Удалить ключ", role: .destructive) { update(nil) }
                            Button("Отмена", role: .cancel) {}
                        } message: {
                            Text("Обработка в облаке отключится. Конспекты останутся на устройстве.")
                        }
                }
            }
            if let error { Text(error).font(.footnote).foregroundStyle(.red) }
            Text("Ключ хранится в связке ключей этого устройства.")
                .font(.footnote).foregroundStyle(AppStyle.secondary)
        }
    }

    private func update(_ key: String?) {
        do {
            try RouterKey.save(key)
            saved = key != nil
            managing = false
            enabled = saved
            draft = ""
            error = nil
        } catch { self.error = error.localizedDescription }
    }
}
