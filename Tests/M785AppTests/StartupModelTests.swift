import CoreGraphics
import Foundation
import XCTest
@testable import M785Core
@testable import M785App

@MainActor private final class StartupEngine: EngineControlling {
    var state: EngineState = .stopped
    var onRadialMenuRequest: ((RadialMenuID, CGPoint) -> Void)?
    var applied = AppSettings.defaults
    var startCount = 0
    var stopCount = 0
    var isConverting = false
    var resultOnStart: EngineState = .running
    var suspendFirstStart = false
    var continuation: CheckedContinuation<Void, Never>?
    func apply(_ settings: AppSettings) { applied = settings }
    func start() async {
        startCount += 1
        let capturedEnabled = applied.enabled
        if suspendFirstStart && startCount == 1 {
            await withCheckedContinuation { continuation = $0 }
        }
        state = resultOnStart
        isConverting = capturedEnabled && (state == .running || state == .deviceAbsent)
    }
    func stop() { stopCount += 1; state = .stopped; isConverting = false }
    func diagnostics() -> DiagnosticsSnapshot { .init(state: state) }
    func radialMenuDidSelect(_ item: RadialItem?) {}
    func finishFirstStart() { continuation?.resume(); continuation = nil }
}

@MainActor private final class StartupLoginService: LoginItemServicing {
    var status: LoginItemStatus = .notRegistered
    var nextStatus: LoginItemStatus = .enabled
    var error: Error?
    var requests: [Bool] = []
    var suspendNextRequest = false
    var continuation: CheckedContinuation<Void, Never>?
    func setEnabled(_ enabled: Bool) async throws {
        requests.append(enabled)
        if suspendNextRequest {
            suspendNextRequest = false
            await withCheckedContinuation { continuation = $0 }
        }
        if let error { throw error }
        status = enabled ? nextStatus : .notRegistered
    }
    func openSettings() {}
}

final class StartupModelTests: XCTestCase {
    @MainActor private func fixture(savedEnabled: Bool = true, restore: Bool = true, corrupt: Bool = false) throws
        -> (AppModel, StartupEngine, StartupLoginService, URL, () -> Void) {
        let suite = "M785StartupModelTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        StartupPreference(defaults: defaults).save(restore)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appendingPathComponent("settings.json")
        var saved = AppSettings.defaults
        saved.enabled = savedEnabled
        try (corrupt ? Data("invalid JSON".utf8) : JSONEncoder().encode(saved)).write(to: file)
        let engine = StartupEngine(), login = StartupLoginService()
        let model = AppModel(engine: engine, settingsFileURL: file, languageDefaults: defaults,
                             startupDefaults: defaults, loginItemService: login)
        return (model, engine, login, file, {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: directory)
        })
    }

    /// 登録や自動開始はinitでは行わず、明示的に許した復元を起動フックで1回行う。
    @MainActor func testOptedInSavedEnabledSessionRestoresOnceWithoutDiskWrites() async throws {
        let (model, engine, login, file, cleanup) = try fixture()
        defer { model.shutdown(); cleanup() }
        let before = try Data(contentsOf: file)
        XCTAssertFalse(model.settings.enabled)
        XCTAssertEqual(engine.startCount, 0)
        await model.startAppSessionIfNeeded()
        await model.startAppSessionIfNeeded()
        XCTAssertEqual(engine.startCount, 1)
        XCTAssertTrue(model.settings.enabled)
        XCTAssertTrue(engine.isConverting)
        XCTAssertEqual(try Data(contentsOf: file), before)
        XCTAssertTrue(login.requests.isEmpty)
    }

    /// 前回停止・復元オフ・破損した設定を勝手に有効化しない。
    @MainActor func testPausedOptedOutAndCorruptSettingsStayInactive() async throws {
        for (enabled, restore, corrupt) in [(false, true, false), (true, false, false), (true, true, true)] {
            let (model, engine, _, file, cleanup) = try fixture(savedEnabled: enabled, restore: restore, corrupt: corrupt)
            let before = try Data(contentsOf: file)
            await model.startAppSessionIfNeeded()
            XCTAssertFalse(model.settings.enabled)
            XCTAssertEqual(engine.startCount, 0)
            XCTAssertEqual(try Data(contentsOf: file), before)
            model.shutdown(); cleanup()
        }
    }

    /// 権限がない場合は読み取り結果を表示し、保存した希望や元ファイルを壊さない。
    @MainActor func testMissingPermissionsLeaveConversionOffWithoutChangingSavedIntent() async throws {
        let (model, engine, _, file, cleanup) = try fixture()
        defer { model.shutdown(); cleanup() }
        let before = try Data(contentsOf: file)
        engine.resultOnStart = .needsPermission([.accessibility])
        await model.startAppSessionIfNeeded()
        XCTAssertFalse(model.settings.enabled)
        XCTAssertFalse(engine.applied.enabled)
        XCTAssertEqual(model.diagnostics.state, .needsPermission([.accessibility]))
        XCTAssertEqual(try Data(contentsOf: file), before)
    }

    /// 復元設定だけを変えても、現在の変換やマウス設定は変えない。
    @MainActor func testRestorePreferenceDoesNotModifyMouseSettingsOrEngine() throws {
        let (model, engine, _, file, cleanup) = try fixture(restore: false)
        defer { model.shutdown(); cleanup() }
        let before = try Data(contentsOf: file)
        let calls = [engine.startCount, engine.stopCount]
        model.setRestoreEnabledOnLaunch(true)
        XCTAssertTrue(model.restoreEnabledOnLaunch)
        XCTAssertEqual([engine.startCount, engine.stopCount], calls)
        XCTAssertEqual(try Data(contentsOf: file), before)
    }

    /// OSが承認待ちや失敗を返した場合、アプリだけで登録済みと表示しない。
    @MainActor func testLoginStatusReflectsServiceApprovalAndErrors() async throws {
        let (model, _, login, file, cleanup) = try fixture()
        defer { model.shutdown(); cleanup() }
        let before = try Data(contentsOf: file)
        login.nextStatus = .requiresApproval
        await model.setLaunchAtLogin(true)
        XCTAssertEqual(model.loginItemStatus, .requiresApproval)
        login.error = NSError(domain: "StartupTest", code: 1)
        await model.setLaunchAtLogin(false)
        XCTAssertEqual(model.loginItemStatus, .requiresApproval)
        XCTAssertNotNil(model.validationErrorMessage)
        XCTAssertEqual(try Data(contentsOf: file), before)
    }

    @MainActor private func waitForSuspendedStart(_ engine: StartupEngine) async {
        for _ in 0..<100 where engine.continuation == nil { await Task.yield() }
        XCTAssertNotNil(engine.continuation)
    }

    /// 二重操作で同じOSログイン項目を同時に登録しない。
    @MainActor func testLoginItemChangesAreSerialized() async throws {
        let (model, _, login, _, cleanup) = try fixture()
        defer { model.shutdown(); cleanup() }
        login.suspendNextRequest = true
        let first = Task { @MainActor in await model.setLaunchAtLogin(true) }
        for _ in 0..<100 where login.continuation == nil { await Task.yield() }
        XCTAssertNotNil(login.continuation)
        await model.setLaunchAtLogin(true)
        XCTAssertEqual(login.requests, [true])
        login.continuation?.resume(); login.continuation = nil
        await first.value
        XCTAssertEqual(model.loginItemStatus, .enabled)
    }

    /// 起動フックより先に本人が診断を始めた場合、その診断を再起動で覆さない。
    @MainActor func testManualDiagnosticBeforeLaunchHookPreventsAutomaticRestore() async throws {
        let (model, engine, _, _, cleanup) = try fixture()
        defer { model.shutdown(); cleanup() }
        await model.startInputCheck()
        let calls = engine.startCount
        await model.startAppSessionIfNeeded()
        XCTAssertFalse(model.settings.enabled)
        XCTAssertFalse(engine.isConverting)
        XCTAssertEqual(engine.startCount, calls)
    }

    /// 遅れた自動開始が、本人の「停止」を覆して実エンジンを動かさない。
    @MainActor func testExplicitStopWinsOverSuspendedStartup() async throws {
        let (model, engine, _, file, cleanup) = try fixture()
        defer { model.shutdown(); cleanup() }
        engine.suspendFirstStart = true
        let startup = Task { @MainActor in await model.startAppSessionIfNeeded() }
        await waitForSuspendedStart(engine)
        await model.setEnabled(false)
        let afterStop = try Data(contentsOf: file)
        engine.finishFirstStart()
        await startup.value
        XCTAssertFalse(model.settings.enabled)
        XCTAssertFalse(engine.isConverting)
        XCTAssertEqual(engine.state, .stopped)
        XCTAssertEqual(try Data(contentsOf: file), afterStop)
    }

    /// 診断開始後に古い復元が完了しても、読み取り専用の状態へ整える。
    @MainActor func testReadOnlyDiagnosticWinsOverSuspendedStartup() async throws {
        let (model, engine, _, file, cleanup) = try fixture()
        defer { model.shutdown(); cleanup() }
        engine.suspendFirstStart = true
        let startup = Task { @MainActor in await model.startAppSessionIfNeeded() }
        await waitForSuspendedStart(engine)
        await model.startInputCheck()
        let afterDiagnostic = try Data(contentsOf: file)
        engine.finishFirstStart()
        await startup.value
        XCTAssertFalse(model.settings.enabled)
        XCTAssertFalse(engine.isConverting)
        XCTAssertEqual(engine.state, .running)
        XCTAssertEqual(try Data(contentsOf: file), afterDiagnostic)
    }

    /// 終了時は保存済みの有効希望を保ちつつ、遅れた復元の実行だけを止める。
    @MainActor func testShutdownWinsWithoutClearingSavedEnabledPreference() async throws {
        let (model, engine, _, file, cleanup) = try fixture()
        defer { model.shutdown(); cleanup() }
        let before = try Data(contentsOf: file)
        engine.suspendFirstStart = true
        let startup = Task { @MainActor in await model.startAppSessionIfNeeded() }
        await waitForSuspendedStart(engine)
        model.shutdown()
        engine.finishFirstStart()
        await startup.value
        XCTAssertFalse(engine.isConverting)
        XCTAssertEqual(engine.state, .stopped)
        XCTAssertEqual(try Data(contentsOf: file), before)
    }

    /// 本人が有効にした新しい処理を、古い復元の取消しで停止させない。
    @MainActor func testExplicitEnableIsPreservedWhenOldStartupCompletes() async throws {
        let (model, engine, _, _, cleanup) = try fixture()
        defer { model.shutdown(); cleanup() }
        engine.suspendFirstStart = true
        let startup = Task { @MainActor in await model.startAppSessionIfNeeded() }
        await waitForSuspendedStart(engine)
        await model.setEnabled(true)
        let stopsBeforeCompletion = engine.stopCount
        engine.finishFirstStart()
        await startup.value
        XCTAssertTrue(model.settings.enabled)
        XCTAssertTrue(engine.isConverting)
        XCTAssertEqual(engine.stopCount, stopsBeforeCompletion)
    }

    /// 停止・再読込・インポート・初期化も、遅れた起動より本人操作を優先する。
    @MainActor func testOtherStopOperationsWinOverSuspendedStartup() async throws {
        for operation in ["stopInputCheck", "reload", "import", "reset"] {
            let (model, engine, _, file, cleanup) = try fixture()
            engine.suspendFirstStart = true
            let startup = Task { @MainActor in await model.startAppSessionIfNeeded() }
            await waitForSuspendedStart(engine)
            switch operation {
            case "stopInputCheck": model.stopInputCheck()
            case "reload": model.reloadSettingsFromDisk()
            case "import":
                model.pendingConfirmation = .importSettings(url: file, settings: AppSettings.defaults)
                model.confirmPendingAction()
            default:
                model.pendingConfirmation = .resetDefaults
                model.confirmPendingAction()
            }
            let afterOperation = try Data(contentsOf: file)
            engine.finishFirstStart()
            await startup.value
            XCTAssertFalse(model.settings.enabled, operation)
            XCTAssertFalse(engine.isConverting, operation)
            XCTAssertEqual(engine.state, .stopped, operation)
            XCTAssertEqual(try Data(contentsOf: file), afterOperation, operation)
            model.shutdown(); cleanup()
        }
    }

    /// ログイン直後にBluetoothが未接続でも、変換の希望を失わず接続待ちにする。
    @MainActor func testDisconnectedStartupRetainsEnabledIntent() async throws {
        let (model, engine, _, file, cleanup) = try fixture()
        defer { model.shutdown(); cleanup() }
        let before = try Data(contentsOf: file)
        engine.resultOnStart = .deviceAbsent
        await model.startAppSessionIfNeeded()
        XCTAssertTrue(model.settings.enabled)
        XCTAssertEqual(model.diagnostics.state, .deviceAbsent)
        XCTAssertEqual(try Data(contentsOf: file), before)
    }
}
