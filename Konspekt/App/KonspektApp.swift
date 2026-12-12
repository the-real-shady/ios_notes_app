import SwiftUI

@main
struct KonspektApp: App {
    @StateObject private var appearance = AppearanceStore()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(appearance)
                .background {
                    WindowAppearance(setting: appearance.setting)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
        }
    }
}
