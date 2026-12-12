import SwiftUI
import UIKit

enum AppStyle {
    static let background = dynamic(light: 0xF7F6F1, dark: 0x111217)
    static let surface = dynamic(light: 0xFFFFFF, dark: 0x1C1D24)
    static let ink = dynamic(light: 0x1B1C24, dark: 0xF3F1E9)
    static let secondary = dynamic(light: 0x646B7A, dark: 0x9CA2AE)
    /// Акцент для текста, иконок и индикаторов.
    static let blue = dynamic(light: 0x3345DB, dark: 0x8D98FF)
    /// Заливка кнопок с белым текстом.
    static let solidBlue = dynamic(light: 0x3345DB, dark: 0x4B58DE)
    static let paleBlue = dynamic(light: 0xE7E9FF, dark: 0x242847)
    static let border = dynamic(light: 0xE7E5DD, dark: 0x30333C)
    static let pale = dynamic(light: 0xEEECE2, dark: 0x25272E)
    static let yellow = dynamic(light: 0xF8DC4C, dark: 0xF8DC4C)
    static let green = dynamic(light: 0x2E8B62, dark: 0x4BB488)
    static let solidGreen = dynamic(light: 0x2E8B62, dark: 0x2F8F66)
    static let amber = dynamic(light: 0xE09A1B, dark: 0xF0B03C)
    static let solidAmber = dynamic(light: 0xE09A1B, dark: 0xC98A1D)
    static let coral = dynamic(light: 0xD9534F, dark: 0xEF726D)
    static let solidCoral = dynamic(light: 0xD9534F, dark: 0xC74C48)
    static let slate = dynamic(light: 0x9AA0AC, dark: 0x98A0AE)

    /// Выбранный сегмент: в тёмной теме инвертируется, чтобы текст оставался контрастным.
    static let selectionFill = dynamic(light: 0x1B1C24, dark: 0xF3F1E9)
    static let selectionText = dynamic(light: 0xFFFFFF, dark: 0x1B1C24)
    static let skeleton = dynamic(light: 0xCDD0D9, dark: 0x3B3E48)
    static let tabBarStroke = dynamic(light: 0xFFFFFF, dark: 0x343741)

    static let heroStart = dynamic(light: 0x1B1C24, dark: 0x1E2029)
    static let heroEnd = dynamic(light: 0x2B2D3B, dark: 0x2C2E3C)
    static let heroAccentText = Color(hex: 0x1B1C24)

    static func heading(_ size: CGFloat) -> Font {
        .system(size: size, weight: .bold, design: .serif)
    }

    private static func dynamic(light: UInt, dark: UInt) -> Color {
        Color(uiColor: UIColor { traits in
            UIColor(hex: traits.userInterfaceStyle == .dark ? dark : light)
        })
    }
}

extension Color {
    init(hex: UInt) {
        self.init(red: Double((hex >> 16) & 0xff) / 255,
                  green: Double((hex >> 8) & 0xff) / 255,
                  blue: Double(hex & 0xff) / 255)
    }
}

private extension UIColor {
    convenience init(hex: UInt) {
        self.init(red: CGFloat((hex >> 16) & 0xff) / 255,
                  green: CGFloat((hex >> 8) & 0xff) / 255,
                  blue: CGFloat(hex & 0xff) / 255,
                  alpha: 1)
    }
}

struct Surface: ViewModifier {
    var radius: CGFloat = 20
    func body(content: Content) -> some View {
        content.background(AppStyle.surface, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).stroke(AppStyle.border, lineWidth: 1))
    }
}

extension View {
    func surface(_ radius: CGFloat = 20) -> some View { modifier(Surface(radius: radius)) }
}

struct CircleIconButton: View {
    let symbol: String
    var label: String
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 17, weight: .semibold))
                .foregroundStyle(AppStyle.ink).frame(width: 46, height: 46)
                .background(AppStyle.surface, in: Circle()).overlay(Circle().stroke(AppStyle.border))
        }.accessibilityLabel(label)
    }
}
