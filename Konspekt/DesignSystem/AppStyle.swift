import SwiftUI

enum AppStyle {
    static let background = Color(hex: 0xF7F6F1)
    static let ink = Color(hex: 0x1B1C24)
    static let secondary = Color(hex: 0x646B7A)
    static let blue = Color(hex: 0x3345DB)
    static let paleBlue = Color(hex: 0xE7E9FF)
    static let border = Color(hex: 0xE7E5DD)
    static let pale = Color(hex: 0xEEECE2)
    static let yellow = Color(hex: 0xF8DC4C)
    static let green = Color(hex: 0x2E8B62)
    static let amber = Color(hex: 0xE09A1B)
    static let coral = Color(hex: 0xD9534F)
    static let slate = Color(hex: 0x9AA0AC)

    static func heading(_ size: CGFloat) -> Font {
        .system(size: size, weight: .bold, design: .serif)
    }
}

extension Color {
    init(hex: UInt) {
        self.init(red: Double((hex >> 16) & 0xff) / 255,
                  green: Double((hex >> 8) & 0xff) / 255,
                  blue: Double(hex & 0xff) / 255)
    }
}

struct Surface: ViewModifier {
    var radius: CGFloat = 20
    func body(content: Content) -> some View {
        content.background(.white, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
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
                .background(.white, in: Circle()).overlay(Circle().stroke(AppStyle.border))
        }.accessibilityLabel(label)
    }
}
