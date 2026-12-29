import SwiftUI

struct SettingsView: View {
    @Binding var showModels: Bool
    @EnvironmentObject private var appearance: AppearanceStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                Text("Настройки")
                    .font(AppStyle.heading(34))
                    .foregroundStyle(AppStyle.ink)
                    .accessibilityAddTraits(.isHeader)
                RouterSettings()
                appearanceSection
                modelSection
            }
            .padding(.horizontal, 20)
            .padding(.top, 18)
            .padding(.bottom, 24)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private var appearanceSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Оформление")
                .font(AppStyle.heading(23))
                .foregroundStyle(AppStyle.ink)
                .accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) {
                ForEach(Array(AppearanceSetting.allCases.enumerated()), id: \.element.id) { index, option in
                    if index > 0 {
                        Rectangle().fill(AppStyle.border).frame(height: 1).padding(.leading, 66)
                    }
                    appearanceRow(option)
                }
            }
            .surface(22)
            Text("Системная тема переключается вместе с оформлением iOS.")
                .font(.system(size: 12))
                .foregroundStyle(AppStyle.secondary)
        }
    }

    private func appearanceRow(_ option: AppearanceSetting) -> some View {
        let selected = appearance.setting == option
        return Button {
            withAnimation(.snappy(duration: 0.2)) { appearance.setting = option }
        } label: {
            HStack(spacing: 13) {
                Image(systemName: option.systemImage)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(selected ? AppStyle.blue : AppStyle.secondary)
                    .frame(width: 38, height: 38)
                    .background(selected ? AppStyle.paleBlue : AppStyle.pale, in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(option.title)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(AppStyle.ink)
                    Text(option.subtitle)
                        .font(.system(size: 12))
                        .foregroundStyle(AppStyle.secondary)
                }
                Spacer(minLength: 8)
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(selected ? AppStyle.blue : AppStyle.border)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
        .accessibilityLabel("\(option.title), \(option.subtitle)")
    }

    private var modelSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Модель")
                .font(AppStyle.heading(23))
                .foregroundStyle(AppStyle.ink)
                .accessibilityAddTraits(.isHeader)
            Button { showModels = true } label: {
                HStack(spacing: 14) {
                    Image(systemName: "cpu")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(AppStyle.blue)
                        .frame(width: 38, height: 38)
                        .background(AppStyle.paleBlue, in: Circle())
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Модель на устройстве")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(AppStyle.ink)
                        Text("Загрузка и проверка")
                            .font(.system(size: 12))
                            .foregroundStyle(AppStyle.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(AppStyle.secondary)
                }
                .padding(16)
                .frame(maxWidth: .infinity)
                .surface(22)
            }
            .buttonStyle(.plain)
        }
    }
}

struct WelcomeView: View {
    var finish: () -> Void
    @State private var setup = false
    @AppStorage("cloudScan") private var cloud = false

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    Image(systemName: "books.vertical.fill")
                        .font(.system(size: 36)).foregroundStyle(.white)
                        .frame(width: 76, height: 76).background(AppStyle.solidBlue, in: RoundedRectangle(cornerRadius: 20))
                    Text("Первый конспект").font(AppStyle.heading(34))
                    step("doc.viewfinder", "Добавьте страницы", "Снимите их камерой или выберите фото по порядку.")
                    step("text.viewfinder", "Проверьте текст", "На устройстве можно распознать и исправить текст. Для тезисов скачайте модель в настройках или подключите облако.")
                    step("rectangle.stack", "Повторяйте по карточкам", "Откройте «Главное» и создайте набор. Следующее занятие появится в разделе «Учить».")
                    if setup { RouterSettings().id("router").onAppear { proxy.scrollTo("router", anchor: .bottom) } }
                }.padding(24)
            }
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 12) {
                    Button(action: finish) {
                        Text(cloud ? "Продолжить" : "Начать на устройстве")
                            .font(.headline).frame(maxWidth: .infinity, minHeight: 40).foregroundStyle(.white)
                    }
                    .buttonStyle(.borderedProminent).tint(AppStyle.solidBlue)
                    if !setup {
                        Button("Подключить облако") { setup = true }.frame(minHeight: 44)
                    }
                }.padding(.horizontal, 24).padding(.vertical, 12).background(AppStyle.background)
            }
        }
        .foregroundStyle(AppStyle.ink).background(AppStyle.background)
    }

    private func step(_ symbol: String, _ title: String, _ body: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol).frame(width: 26).foregroundStyle(AppStyle.blue)
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.headline)
                Text(body).font(.subheadline).foregroundStyle(AppStyle.secondary)
            }
        }
    }
}
