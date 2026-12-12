import SwiftUI
import XCTest
@testable import Konspekt

@MainActor
final class AppearanceTests: XCTestCase {
    func testAppearanceMapsToColorScheme() {
        XCTAssertNil(AppearanceSetting.system.colorScheme)
        XCTAssertEqual(AppearanceSetting.light.colorScheme, .light)
        XCTAssertEqual(AppearanceSetting.dark.colorScheme, .dark)
    }

    func testAppearanceMapsToInterfaceStyle() {
        XCTAssertEqual(AppearanceSetting.system.interfaceStyle, .unspecified)
        XCTAssertEqual(AppearanceSetting.light.interfaceStyle, .light)
        XCTAssertEqual(AppearanceSetting.dark.interfaceStyle, .dark)
    }

    func testAppearanceRawValuesRoundTrip() {
        for setting in AppearanceSetting.allCases {
            XCTAssertEqual(AppearanceSetting(rawValue: setting.rawValue), setting)
        }
        XCTAssertNil(AppearanceSetting(rawValue: "unsupported"))
    }

    func testAppearanceCopyIsReadyForSettings() {
        XCTAssertEqual(AppearanceSetting.allCases.map(\.title), ["Системная", "Светлая", "Тёмная"])
        XCTAssertEqual(AppearanceSetting.allCases.map(\.systemImage),
                       ["circle.lefthalf.filled", "sun.max.fill", "moon.fill"])
    }

    func testStorePersistsAndRestoresSelection() throws {
        let suiteName = "appearance-tests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = AppearanceStore(defaults: defaults)
        XCTAssertEqual(store.setting, .system)

        store.setting = .dark
        XCTAssertEqual(defaults.string(forKey: AppearanceSetting.storageKey), "dark")

        store.setting = .light
        store.setting = .dark
        XCTAssertEqual(defaults.string(forKey: AppearanceSetting.storageKey), "dark")

        let reopened = AppearanceStore(defaults: defaults)
        XCTAssertEqual(reopened.setting, .dark)
    }
}
