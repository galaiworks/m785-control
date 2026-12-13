import XCTest
@testable import M785Core

final class SettingsTests: XCTestCase {
    /// 不明な版や入力倍率、過大な手順を受け入れず、保存済み設定を守る。
    func testRejectInvalidImportedConfiguration() throws {
        let base = AppSettings.defaults
        XCTAssertNoThrow(try SettingsValidator.validate(base))
        var invalid = base
        invalid.schemaVersion = 99
        XCTAssertThrowsError(try SettingsValidator.validate(invalid))
        invalid = base
        invalid.profiles[0].scroll.speed = .nan
        XCTAssertThrowsError(try SettingsValidator.validate(invalid))
        invalid = base
        invalid.profiles = (0..<33).map { .init(name: "\($0)", bundleID: $0 == 0 ? nil : "app.\($0)") }
        XCTAssertThrowsError(try SettingsValidator.validate(invalid))
        invalid = base
        invalid.profiles[0].buttons[.b4] = .sequence(Array(repeating: .init(action: .none), count: 17))
        XCTAssertThrowsError(try SettingsValidator.validate(invalid))
        invalid = base
        invalid.profiles[0].buttons[.b4] = .launchApp(path: "relative.app")
        XCTAssertThrowsError(try SettingsValidator.validate(invalid))
        invalid = base
        invalid.menus[0].items[0].action = .radialMenu(invalid.menus[0].id)
        XCTAssertThrowsError(try SettingsValidator.validate(invalid))
        invalid = base
        var nested: Action = .none
        for _ in 0..<4 { nested = .sequence([.init(action: nested)]) }
        invalid.profiles[0].buttons[.b4] = nested
        XCTAssertThrowsError(try SettingsValidator.validate(invalid))
    }

    /// アプリ固有のボタンだけを上書きし、未指定ボタンはグローバルに追従する。
    func testProfileFallbackAndPerButtonInheritance() {
        let global = Profile(name: "共通", buttons: [.b3: .systemAction(.missionControl), .b4: .systemAction(.back)])
        let app = Profile(name: "個別", bundleID: "example.editor", buttons: [.b4: .keyCombo(keyCode: 8, modifiers: 1 << 20)])
        let settings = AppSettings(profiles: [global, app])
        let resolved = ProfileResolver.resolve(settings: settings, bundleID: "example.editor")
        XCTAssertEqual(resolved.id, app.id)
        XCTAssertEqual(resolved.buttons[.b4], app.buttons[.b4])
        XCTAssertEqual(resolved.buttons[.b3], global.buttons[.b3])
        XCTAssertEqual(ProfileResolver.resolve(settings: settings, bundleID: "unknown").id, global.id)
    }

    /// 独自JSONを往復しても、設定したアクションが失われない。
    func testConfigurationRoundTrip() throws {
        var settings = AppSettings.defaults
        settings.profiles[0].buttons[.b7] = .gesture(.init(actions: [.left: .systemAction(.back), .tap: .mouseButton(2)]))
        let data = try JSONEncoder().encode(settings)
        XCTAssertEqual(try JSONDecoder().decode(AppSettings.self, from: data), settings)
    }
}
