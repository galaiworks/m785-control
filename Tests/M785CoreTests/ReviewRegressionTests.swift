import XCTest
@testable import M785Core

final class ReviewRegressionTests: XCTestCase {
    func testUnknownReleaseRequiresCleanupOnlyForCapturedRemap() {
        var table = HeldActionTable()
        table.press(serviceID: 42, button: .b4, action: .keyCombo(keyCode: 8, modifiers: 1 << 20))
        XCTAssertTrue(table.requiresCleanupForUnmatchedRelease(button: .b4))
        XCTAssertFalse(table.requiresCleanupForUnmatchedRelease(button: .b3))
        table.press(serviceID: 42, button: .b3, action: .passthrough)
        XCTAssertFalse(table.requiresCleanupForUnmatchedRelease(button: .b3))
    }
    func testRejectUnexecutableNestedGesture() {
        var settings = AppSettings.defaults
        settings.profiles[0].buttons[.b4] = .gesture(.init(actions: [.left: .gesture(.init())]))
        XCTAssertThrowsError(try SettingsValidator.validate(settings))
    }
    func testRejectExpandedMacroAboveSixteenOperations() {
        var settings = AppSettings.defaults
        let inner = Action.sequence(Array(repeating: Step(action: .none), count: 16))
        settings.profiles[0].buttons[.b4] = .sequence([.init(action: inner), .init(action: inner)])
        XCTAssertThrowsError(try SettingsValidator.validate(settings))
    }
    func testRejectExtremeDelayBeforeWorkloadArithmetic() {
        var settings = AppSettings.defaults
        settings.profiles[0].buttons[.b4] = .sequence([.init(action: .none, delayMs: .min), .init(action: .none, delayMs: .min)])
        XCTAssertThrowsError(try SettingsValidator.validate(settings))
    }
    @MainActor func testSequenceCanStopBetweenImmediateSteps() async {
        let runner = SequenceRunner()
        var seen: [Action] = []
        runner.run([.init(action: .mouseButton(0)), .init(action: .mouseButton(1))], sleeper: { _ in }) { action in
            seen.append(action)
            if seen.count == 1 { Task { @MainActor in runner.cancel() } }
        }
        await runner.waitUntilFinished()
        XCTAssertEqual(seen.count, 1)
    }
}
