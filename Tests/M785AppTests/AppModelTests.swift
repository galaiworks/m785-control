import XCTest
import Foundation
import CoreGraphics
@testable import M785Core
@testable import M785App

@MainActor private final class TestEngine: EngineControlling {
    var state: EngineState = .stopped
    var applied = AppSettings.defaults
    var startCount = 0
    var stopCount = 0
    var applyCount = 0
    var pendingMessage: L10nMessage?
    var history: [DiagnosticEvent] = []
    var onRadialMenuRequest: ((RadialMenuID, CGPoint) -> Void)?
    func start() async { startCount += 1; state = .running }
    func stop() { stopCount += 1; state = .stopped }
    func apply(_ settings: AppSettings) { applyCount += 1; applied = settings }
    func diagnostics() -> DiagnosticsSnapshot {
        if let pendingMessage {
            history.append(.init(source: .action, summary: L10n.text(pendingMessage)))
            self.pendingMessage = nil
        }
        return .init(state: state, recent: history)
    }
    func radialMenuDidSelect(_ item: RadialItem?) {}
}

final class AppModelTests: XCTestCase {
    @MainActor func testBannersTranslateBothTemplateAndValidationReasonAtDisplayTime() throws {
        L10n.testLock.lock()
        let previous = L10n.language
        defer { L10n.setLanguage(previous); L10n.testLock.unlock() }
        L10n.setLanguage(.ja)
        var invalid = AppSettings.defaults
        invalid.schemaVersion = 0
        let failure: NSError
        do { try SettingsValidator.validate(invalid); return XCTFail("Invalid schema accepted") }
        catch { failure = error as NSError }
        let prefix = "設定の検証に失敗しました: {0}"
        let banner = AppBannerMessage.failure(prefix: prefix, error: failure)
        let original = banner.text
        let info = AppBannerMessage.message("現在の設定を保存しました。")
        let osError = NSError(domain: "example.OS", code: 1, userInfo: [NSLocalizedDescriptionKey: "Raw OS error {0}"])
        let osBanner = AppBannerMessage.failure(prefix: prefix, error: osError)
        L10n.setLanguage(.en)
        let reason = L10n.text("この設定ファイルのバージョンには対応していません。")
        XCTAssertEqual(banner.text, L10n.text(.init(key: prefix, args: [reason])))
        XCTAssertNotEqual(banner.text, original)
        XCTAssertEqual(info.text, L10n.text("現在の設定を保存しました。"))
        XCTAssertEqual(osBanner.text, L10n.text(.init(key: prefix, args: ["Raw OS error {0}"])))
    }

    @MainActor func testNewDefaultMenuNamesStayCanonicalAcrossLanguages() throws {
        L10n.testLock.lock()
        let previous = L10n.language
        defer { L10n.setLanguage(previous); L10n.testLock.unlock() }
        let suite = "M785MenuLanguageTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let model = AppModel(engine: TestEngine(), settingsFileURL: folder.appendingPathComponent("settings.json"), languageDefaults: defaults)
        defer { model.shutdown() }
        model.setLanguage(.en)
        model.addRadialMenu()
        let canonical = AppSettings.defaults.menus[0].items.prefix(2).map(\.title)
        XCTAssertEqual(model.settings.menus.last?.items.map(\.title), Array(canonical))
        model.settings.menus = []
        XCTAssertNotNil(model.ensureDefaultRadialMenuID())
        XCTAssertEqual(model.settings.menus[0].items.map(\.title), Array(canonical))
    }

    @MainActor func testLanguageChangeFlushesPendingDiagnosticsInTheOldLanguage() throws {
        L10n.testLock.lock()
        let previous = L10n.language
        defer { L10n.setLanguage(previous); L10n.testLock.unlock() }
        let suite = "M785FlushLanguageTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let engine = TestEngine()
        let model = AppModel(engine: engine, settingsFileURL: folder.appendingPathComponent("settings.json"), languageDefaults: defaults)
        defer { model.shutdown() }
        engine.pendingMessage = "戻る"
        model.setLanguage(.en)
        XCTAssertEqual(model.diagnostics.recent.last?.summary, "戻る")
        XCTAssertEqual(L10n.text("戻る"), "Back")
    }
    @MainActor func testLanguageChangePersistsWithoutTouchingMouseSettingsOrEngine() throws {
        L10n.testLock.lock()
        let previous = L10n.language
        defer { L10n.setLanguage(previous); L10n.testLock.unlock() }
        let suite = "M785AppLanguageTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("settings.json")
        var saved = AppSettings.defaults
        saved.enabled = true
        saved.profiles[0].buttons[.b4] = .systemAction(.back)
        saved.profiles[0].buttons[.b5] = .keyCombo(keyCode: 13, modifiers: 1 << 20)
        let diskBefore = try JSONEncoder().encode(saved)
        try diskBefore.write(to: file)
        let engine = TestEngine()
        let model = AppModel(engine: engine, settingsFileURL: file, languageDefaults: defaults)
        defer { model.shutdown() }
        model.settings.enabled = true
        engine.state = .running
        // Dictionaryの列挙順ではなく、保存対象の実データをバイト単位で比較する。
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let before = try encoder.encode(model.settings)
        let calls = [engine.startCount, engine.stopCount, engine.applyCount]
        model.setLanguage(.en)
        model.setLanguage(.fr)
        XCTAssertEqual(model.language, .fr)
        XCTAssertEqual(LanguagePreference(defaults: defaults).load(), .fr)
        XCTAssertEqual(try encoder.encode(model.settings), before)
        XCTAssertEqual(try Data(contentsOf: file), diskBefore)
        XCTAssertEqual([engine.startCount, engine.stopCount, engine.applyCount], calls)
        XCTAssertEqual(engine.state, .running)
        let reopened = AppModel(engine: TestEngine(), settingsFileURL: file, languageDefaults: defaults)
        defer { reopened.shutdown() }
        XCTAssertEqual(reopened.language, .fr)
    }

    @MainActor func testOnlyCanonicalDefaultDisplayNamesAreLocalized() throws {
        L10n.testLock.lock()
        let previous = L10n.language
        defer { L10n.setLanguage(previous); L10n.testLock.unlock() }
        L10n.setLanguage(.en)
        let global = AppSettings.defaults.profiles[0]
        XCTAssertEqual(LocalizedUserNames.profile(global), L10n.text(.init(key: global.name)))
        let custom = Profile(name: "戻る", bundleID: "com.example.custom")
        XCTAssertEqual(LocalizedUserNames.profile(custom), "戻る")
        XCTAssertEqual(LocalizedUserNames.profile(Profile(name: "自分の全体")), "自分の全体")
        let menu = RadialItem(title: "戻る", action: .none)
        XCTAssertEqual(LocalizedUserNames.menuItem(menu), "戻る")
        XCTAssertEqual(custom.name, "戻る")
    }

    @MainActor func testInputCheckWriteFailureStillClearsEnabledState() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let blocker = folder.appendingPathComponent("not-a-directory")
        try Data("blocker".utf8).write(to: blocker)
        let engine = TestEngine()
        let model = AppModel(engine: engine, settingsFileURL: blocker.appendingPathComponent("settings.json"))
        model.settings.enabled = true
        await model.startInputCheck()
        XCTAssertFalse(model.settings.enabled)
        XCTAssertEqual(engine.state, .stopped)
        model.shutdown()
    }
    @MainActor func testImportNeverEnablesAnAlreadyRunningReadOnlyTap() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let engine = TestEngine()
        let model = AppModel(engine: engine, settingsFileURL: folder.appendingPathComponent("settings.json"))
        await model.startInputCheck()
        var imported = AppSettings.defaults; imported.enabled = true
        model.pendingConfirmation = .importSettings(url: folder.appendingPathComponent("import.json"), settings: imported)
        model.confirmPendingAction()
        XCTAssertFalse(model.settings.enabled)
        XCTAssertFalse(engine.applied.enabled)
        XCTAssertEqual(engine.state, .stopped)
        model.shutdown()
    }
    @MainActor func testDiagnosticStopAlsoClearsEnabledPreference() async {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let model = AppModel(engine: TestEngine(), settingsFileURL: folder.appendingPathComponent("settings.json"))
        await model.setEnabled(true)
        model.stopInputCheck()
        XCTAssertFalse(model.settings.enabled)
        model.shutdown()
    }
    @MainActor func testStartupAndInputCheckNeverEnableConversion() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("settings.json")
        var saved = AppSettings.defaults; saved.enabled = true
        let data = try JSONEncoder().encode(saved); try data.write(to: url)
        let engine = TestEngine()
        let model = AppModel(engine: engine, settingsFileURL: url)
        XCTAssertFalse(model.settings.enabled)
        XCTAssertEqual(try Data(contentsOf: url), data)
        model.settings.enabled = true
        await model.startInputCheck()
        XCTAssertFalse(engine.applied.enabled)
        XCTAssertFalse(model.settings.enabled)
        model.shutdown()
    }
    @MainActor func testExplicitNormalActionOverridesGlobalAndCanReturnToInheritance() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let model = AppModel(engine: TestEngine(), settingsFileURL: folder.appendingPathComponent("settings.json"))
        model.settings.profiles[0].buttons[.b4] = .systemAction(.back)
        let specific = Profile(name: "Editor", bundleID: "example.editor")
        model.settings.profiles.append(specific); model.selectedProfileID = specific.id
        XCTAssertEqual(model.action(for: .b4), .systemAction(.back))
        model.updateAction(.passthrough, for: .b4)
        XCTAssertEqual(ProfileResolver.resolve(settings: model.settings, bundleID: "example.editor").buttons[.b4], .passthrough)
        model.inheritAction(for: .b4)
        XCTAssertEqual(model.action(for: .b4), .systemAction(.back))
        model.shutdown()
    }
    @MainActor func testInvalidExistingSettingsAreNotOverwrittenByAnEdit() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("settings.json"); let broken = Data("invalid JSON".utf8); try broken.write(to: url)
        let model = AppModel(engine: TestEngine(), settingsFileURL: url)
        XCTAssertNotNil(model.loadErrorMessage)
        model.updateAction(.none, for: .b4)
        XCTAssertEqual(try Data(contentsOf: url), broken)
        model.shutdown()
    }
}
