import CoreGraphics
import Foundation
import XCTest
@testable import M785App
@testable import M785Core

/// 初回導入の確認を実入力・OS登録へ流さないための境界。
@MainActor private final class DistributionEngine: EngineControlling {
    var state: EngineState = .stopped
    var applied: AppSettings?
    var starts = 0
    var onRadialMenuRequest: ((RadialMenuID, CGPoint) -> Void)?
    func start() async { starts += 1 }
    func stop() {}
    func apply(_ settings: AppSettings) { applied = settings }
    func diagnostics() -> DiagnosticsSnapshot { .init(state: state) }
    func radialMenuDidSelect(_ item: RadialItem?) {}
}

/// ログイン項目は本人の明示操作があるまで登録しない。
@MainActor private final class DistributionLoginItem: LoginItemServicing {
    var status: LoginItemStatus = .notRegistered
    var changes = 0
    func setEnabled(_ enabled: Bool) async throws { changes += 1 }
    func openSettings() {}
}

final class DistributionDefaultsTests: XCTestCase {
    /// 設定のないMacでプリセットを用意しつつ、入力変換・保存・自動登録は始めない。
    @MainActor func testFreshInstallHasPresetWithoutStartingInputOrRegisteringLogin() throws {
        L10n.testLock.lock()
        let oldLanguage = L10n.language
        defer { L10n.setLanguage(oldLanguage); L10n.testLock.unlock() }
        let suite = "M785DistributionTests." + UUID().uuidString
        let preferences = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { preferences.removePersistentDomain(forName: suite) }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("settings.json")
        let engine = DistributionEngine()
        let login = DistributionLoginItem()
        let model = AppModel(engine: engine, settingsFileURL: file, languageDefaults: preferences,
                             startupDefaults: preferences, loginItemService: login)
        defer { model.shutdown() }
        let buttons = model.settings.profiles[0].buttons
        XCTAssertEqual(buttons[.b3], .systemAction(.missionControl))
        XCTAssertEqual(buttons[.b4], .systemAction(.back))
        XCTAssertEqual(buttons[.b5], .keyCombo(keyCode: 13, modifiers: 1 << 20))
        XCTAssertEqual(Set(buttons.keys), [.b3, .b4, .b5])
        XCTAssertEqual(model.settings.profiles.count, 1)
        XCTAssertFalse(model.settings.enabled)
        XCTAssertFalse(model.restoreEnabledOnLaunch)
        XCTAssertEqual(engine.starts, 0)
        XCTAssertEqual(login.changes, 0)
        XCTAssertEqual(model.loginItemStatus, .notRegistered)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        XCTAssertEqual(engine.applied?.profiles[0].buttons, buttons)
        XCTAssertNoThrow(try SettingsValidator.validate(model.settings))
    }

    /// 以前の設定へ新しい初期割り当てを勝手に混ぜず、保存済みバイトを保護する。
    @MainActor func testExistingConfigurationIsNeverReplacedByDistributionDefaults() throws {
        L10n.testLock.lock()
        let oldLanguage = L10n.language
        defer { L10n.setLanguage(oldLanguage); L10n.testLock.unlock() }
        let suite = "M785DistributionTests." + UUID().uuidString
        let preferences = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { preferences.removePersistentDomain(forName: suite) }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("settings.json")
        // 初期プリセットから作らず、旧版と同じ空の割り当てを独立に保存する。
        let legacy = AppSettings(profiles: [Profile(name: "既存の設定", buttons: [:])])
        let bytes = try JSONEncoder().encode(legacy)
        try bytes.write(to: file)
        let engine = DistributionEngine()
        let model = AppModel(engine: engine, settingsFileURL: file, languageDefaults: preferences,
                             startupDefaults: preferences, loginItemService: DistributionLoginItem())
        defer { model.shutdown() }
        XCTAssertEqual(model.settings, legacy)
        XCTAssertTrue(model.settings.profiles[0].buttons.isEmpty)
        XCTAssertEqual(try Data(contentsOf: file), bytes)
        XCTAssertEqual(engine.starts, 0)
    }
}
