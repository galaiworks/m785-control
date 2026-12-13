import AppKit
import CoreGraphics
import XCTest
import M785Core
@testable import M785Input

@MainActor private final class EngineReference { weak var value: InputEngine? }

@MainActor private final class PassiveEngine: EngineControlling {
    var state: EngineState = .stopped
    var onRadialMenuRequest: ((RadialMenuID, CGPoint) -> Void)?
    func start() async {}
    func stop() {}
    func apply(_ settings: AppSettings) {}
    func diagnostics() -> DiagnosticsSnapshot { .init() }
    func radialMenuDidSelect(_ item: RadialItem?) {}
}

final class ActionSelfTestTests: XCTestCase {
    @MainActor func testExistingProtocolImplementationRefusesWithoutCallingTarget() async {
        var targetChecked = false
        let result = await PassiveEngine().runActionSelfTest(button: .b3, isTargetReady: { targetChecked = true; return true })
        guard case .refused = result else { return XCTFail("未対応実装が実行しました") }
        XCTAssertFalse(targetChecked)
    }

    /// ハードウェアもOSへの投稿も使わず、実down/upと既定イベント構成を通す。
    @MainActor func testThreeConfiguredActionsUseRealExecutorAndReleaseOwnership() async {
        for (button, action, code) in [(PhysicalButton.b3, Action.systemAction(.missionControl), UInt16(126)),
                                      (.b4, .systemAction(.back), 33), (.b5, .keyCombo(keyCode: 13, modifiers: 1 << 20), 13)] {
            var events: [CGEvent] = []
            let executor = ActionExecutor(transport: KeyEventTransport(post: { events.append($0) }))
            let engine = InputEngine(executor: executor, selfTestEnvironment: { .init() }, selfTestWait: {})
            var settings = AppSettings.defaults
            settings.enabled = true
            settings.profiles[0].buttons[button] = action
            engine.apply(settings)
            let result = await engine.runActionSelfTest(button: button, isTargetReady: { true })
            guard case let .executed(actual, _, posted, failed) = result else { return XCTFail("送信経路に到達しませんでした") }
            XCTAssertEqual(actual, action)
            XCTAssertEqual(posted, 4)
            XCTAssertEqual(failed, 0)
            XCTAssertEqual(events.filter { $0.type == .keyDown }.map { $0.getIntegerValueField(.keyboardEventKeycode) }, [Int64(code)])
            XCTAssertTrue(events.allSatisfy { $0.getIntegerValueField(.eventSourceUserData) == SyntheticEvent.marker })
            XCTAssertEqual(executor.outstandingActionCount, 0)
            XCTAssertEqual(engine.diagnostics().heldActions, 0)
            if code == 33 {
                let native = events.first { $0.type == .keyDown }.flatMap { NSEvent(cgEvent: $0) }
                XCTAssertEqual(native?.charactersIgnoringModifiers, "[")
                XCTAssertTrue(native?.modifierFlags.contains(.command) == true)
            }
        }
    }

    /// 前提の各欠落を個別に拒否し、ボタンの論理入力を生成しない。
    @MainActor func testEveryMissingPreconditionProducesNoPosts() async {
        let mutations: [(inout ActionSelfTestEnvironment) -> Void] = [
            { $0.enabled = false }, { $0.tapEnabled = false }, { $0.connected = false },
            { $0.permissionsGranted = false }, { $0.ownAppIsFront = false }, { $0.running = false }, { $0.heldCount = 1 }
        ]
        for mutation in mutations {
            var environment = ActionSelfTestEnvironment()
            mutation(&environment)
            let fixedEnvironment = environment
            var posts = 0
            let engine = InputEngine(executor: ActionExecutor(transport: KeyEventTransport(post: { _ in posts += 1 })),
                                     selfTestEnvironment: { fixedEnvironment }, selfTestWait: {})
            guard case .refused = await engine.runActionSelfTest(button: .b3, isTargetReady: { true }) else { return XCTFail("前提欠落を拒否しませんでした") }
            XCTAssertEqual(posts, 0)
        }
    }

    @MainActor func testTargetIsRecheckedImmediatelyBeforeDown() async {
        var posts = 0
        var checks = 0
        let engine = InputEngine(executor: ActionExecutor(transport: KeyEventTransport(post: { _ in posts += 1 })),
                                 selfTestEnvironment: { .init() }, selfTestWait: {})
        var settings = AppSettings.defaults; settings.enabled = true
        settings.profiles[0].buttons[.b5] = .keyCombo(keyCode: 13, modifiers: 1 << 20)
        engine.apply(settings)
        let result = await engine.runActionSelfTest(button: .b5, isTargetReady: { checks += 1; return checks == 1 })
        guard case .refused = result else { return XCTFail("前面変更を拒否しませんでした") }
        XCTAssertEqual(checks, 2)
        XCTAssertEqual(posts, 0)
    }

    @MainActor func testUnsupportedActionNeverLaunchesOrPosts() async {
        var posts = 0
        let engine = InputEngine(executor: ActionExecutor(transport: KeyEventTransport(post: { _ in posts += 1 })),
                                 selfTestEnvironment: { .init() }, selfTestWait: {})
        var settings = AppSettings.defaults; settings.enabled = true
        settings.profiles[0].buttons[.b3] = .mouseButton(0)
        engine.apply(settings)
        guard case .unsupported = await engine.runActionSelfTest(button: .b3, isTargetReady: { true }) else { return XCTFail("非対応を拒否しませんでした") }
        XCTAssertEqual(posts, 0)
    }

    /// 停止と再読込の後、旧awaitのUpで新しい同一キーを解放しない。
    @MainActor func testCancelledGenerationDoesNotReleaseNewOwner() async {
        for operation in 0..<3 {
            let reference = EngineReference()
            let executor = ActionExecutor(transport: KeyEventTransport(post: { _ in }))
            var settings = AppSettings.defaults; settings.enabled = true
            settings.profiles[0].buttons[.b5] = .keyCombo(keyCode: 13, modifiers: 1 << 20)
            let reloadedSettings = settings
            let engine = InputEngine(executor: executor, selfTestEnvironment: { .init() }, selfTestWait: {
                switch operation {
                case 0: reference.value?.stop()
                case 1: reference.value?.apply(reloadedSettings)
                default: reference.value?.devicesChanged([])
                }
                executor.key(13, flags: 1 << 20, down: true)
            }, targetServiceIDsForTesting: [42])
            reference.value = engine
            engine.apply(settings)
            let result = await engine.runActionSelfTest(button: .b5, isTargetReady: { true })
            XCTAssertEqual(result, .cancelled)
            XCTAssertEqual(executor.outstandingActionCount, 1)
            executor.releaseAll()
            XCTAssertEqual(executor.outstandingActionCount, 0)
        }
    }

    @MainActor func testUpIsSentEvenWhenTheTargetChangesAfterDown() async {
        var ready = true
        var events: [CGEvent] = []
        let executor = ActionExecutor(transport: KeyEventTransport(post: { events.append($0) }))
        let engine = InputEngine(executor: executor, selfTestEnvironment: { .init() }, selfTestWait: { ready = false })
        var settings = AppSettings.defaults; settings.enabled = true
        settings.profiles[0].buttons[.b5] = .keyCombo(keyCode: 13, modifiers: 1 << 20)
        engine.apply(settings)
        guard case .executed = await engine.runActionSelfTest(button: .b5, isTargetReady: { ready }) else { return XCTFail("押下後の解放に失敗しました") }
        XCTAssertEqual(events.count, 4)
        XCTAssertEqual(executor.outstandingActionCount, 0)
    }

    @MainActor func testReleaseFailureStaysVisibleAndHasBoundedCleanup() async {
        var attempts = 0
        let executor = ActionExecutor(transport: KeyEventTransport(make: { code, _, down in
            if code == 13 && !down { attempts += 1; return nil }
            return CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down)
        }, post: { _ in }))
        let engine = InputEngine(executor: executor, selfTestEnvironment: { .init() }, selfTestWait: {})
        var settings = AppSettings.defaults; settings.enabled = true
        settings.profiles[0].buttons[.b5] = .keyCombo(keyCode: 13, modifiers: 1 << 20)
        engine.apply(settings)
        guard case .releaseFailed = await engine.runActionSelfTest(button: .b5, isTargetReady: { true }) else { return XCTFail("解放失敗を隠しました") }
        XCTAssertEqual(attempts, 2)
        XCTAssertGreaterThan(engine.diagnostics().heldActions, 0)
        guard case .failed = engine.state else { return XCTFail("failed状態を残しませんでした") }
        await engine.start()
        guard case .failed = engine.state else { return XCTFail("未解放のまま再開しました") }
        XCTAssertEqual(attempts, 2)
    }

    /// 待機中の本人の新しい押下を、試験完了時のcleanupに巻き込まない。
    @MainActor func testPhysicalPressCancelsTestAndKeepsNewOwnership() async {
        let reference = EngineReference()
        let executor = ActionExecutor(transport: KeyEventTransport(post: { _ in }))
        let event = CGEvent(mouseEventSource: nil, mouseType: .otherMouseDown, mouseCursorPosition: .zero,
                            mouseButton: CGMouseButton(rawValue: 4)!)
        guard let event, let senderField = CGEventField(rawValue: 87) else { return XCTFail("メモリイベント生成失敗") }
        event.setIntegerValueField(senderField, value: 42)
        let engine = InputEngine(executor: executor, selfTestEnvironment: { .init() }, selfTestWait: {
            _ = reference.value?.receive(.otherMouseDown, event)
        }, targetServiceIDsForTesting: [42])
        reference.value = engine
        var settings = AppSettings.defaults; settings.enabled = true
        settings.profiles[0].buttons[.b5] = .keyCombo(keyCode: 13, modifiers: 1 << 20)
        engine.apply(settings)
        let result = await engine.runActionSelfTest(button: .b5, isTargetReady: { true })
        XCTAssertEqual(result, .cancelled)
        XCTAssertEqual(executor.outstandingActionCount, 1)
        event.type = .otherMouseUp
        _ = engine.receive(.otherMouseUp, event)
        XCTAssertEqual(executor.outstandingActionCount, 0)
    }
}
