import SwiftUI

struct SettingsView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Настройки").font(AppStyle.heading(34)).foregroundStyle(AppStyle.ink)
                Text("Настройки будут здесь")
                    .font(.body)
                    .foregroundStyle(AppStyle.secondary)
                    .padding(18)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .surface()
            }.padding(.horizontal, 20).padding(.top, 18)
        }
    }
}
