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
