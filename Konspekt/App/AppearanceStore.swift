import SwiftUI

/// Единственный источник истины для темы: хранит выбор, пишет его в UserDefaults
/// и публикует изменения, чтобы окно сразу перекрашивалось.
@MainActor
final class AppearanceStore: ObservableObject {
    @Published var setting: AppearanceSetting {
        didSet {
            guard setting != oldValue else { return }
            defaults.set(setting.rawValue, forKey: AppearanceSetting.storageKey)
        }
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let stored = defaults.string(forKey: AppearanceSetting.storageKey)
        setting = stored.flatMap(AppearanceSetting.init(rawValue:)) ?? .system
    }
}
