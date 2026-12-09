import SwiftUI

struct SettingsView: View {
    @Binding var showModels: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Настройки").font(AppStyle.heading(34)).foregroundStyle(AppStyle.ink)
                Button { showModels = true } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 5) {
                            Text("Модель на устройстве").foregroundStyle(AppStyle.ink)
                            Text("Загрузка и проверка").font(.subheadline).foregroundStyle(AppStyle.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(AppStyle.secondary)
                    }
                    .padding(18)
                    .surface()
                }
            }.padding(.horizontal, 20).padding(.top, 18)
        }
    }
}
