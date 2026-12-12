import SwiftUI
import UIKit

/// Применяет тему к окну через UIKit. В отличие от `preferredColorScheme`,
/// этот способ стабильно переключается в обе стороны и после повторных смен.
struct WindowAppearance: UIViewRepresentable {
    let setting: AppearanceSetting

    func makeUIView(context: Context) -> AppearanceView {
        let view = AppearanceView()
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = false
        view.setting = setting
        return view
    }

    func updateUIView(_ uiView: AppearanceView, context: Context) {
        uiView.setting = setting
    }

    final class AppearanceView: UIView {
        var setting: AppearanceSetting = .system {
            didSet {
                guard setting != oldValue else { return }
                apply()
            }
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            apply()
        }

        private func apply() {
            guard let window, window.overrideUserInterfaceStyle != setting.interfaceStyle else { return }
            window.overrideUserInterfaceStyle = setting.interfaceStyle
        }
    }
}
