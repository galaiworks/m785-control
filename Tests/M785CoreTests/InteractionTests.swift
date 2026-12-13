import XCTest
@testable import M785Core

final class InteractionTests: XCTestCase {
    func testHeldActionSurvivesProfileChangeAndReleasesExactlyOnce() {
        var table = HeldActionTable()
        let first = Action.keyCombo(keyCode: 8, modifiers: 1 << 20)
        table.press(serviceID: 1, button: .b4, action: first)
        XCTAssertEqual(table.press(serviceID: 1, button: .b4, action: .none), first)
        XCTAssertEqual(table.count, 1)
        XCTAssertNil(table.release(serviceID: 2, button: .b4))
        XCTAssertEqual(table.release(serviceID: 1, button: .b4), first)
        XCTAssertNil(table.release(serviceID: 1, button: .b4))
        for button in [PhysicalButton.b1, .b2, .b3] { table.press(serviceID: 1, button: button, action: first) }
        XCTAssertEqual(table.releaseAll().count, 3)
        XCTAssertEqual(table.count, 0)
    }
    func testGestureThresholdDirectionsAndReset() {
        var gesture = GestureRecognizer()
        gesture.move(x: 30, y: 10)
        XCTAssertEqual(gesture.direction(threshold: 40), .tap)
        gesture.move(x: 10, y: 0)
        XCTAssertEqual(gesture.direction(threshold: 40), .right)
        gesture.reset()
        gesture.move(x: -50, y: 60)
        XCTAssertEqual(gesture.direction(threshold: 40), .down)
        gesture.reset()
        XCTAssertEqual(gesture.direction(threshold: 40), .tap)
    }
    func testScrollUsesIndependentAxesAndBoundedMultiplier() {
        let settings = ScrollSettings(invertVertical: true, invertHorizontal: false, speed: 2)
        let result = ScrollTransformer.transform(x: 3, y: 4, settings: settings)
        XCTAssertEqual(result.x, 6)
        XCTAssertEqual(result.y, -8)
        XCTAssertEqual(ScrollTransformer.transform(x: 1, y: 0, settings: .init(speed: 99)).x, 4)
    }
    func testOnlyMatchedButtonDownUpdatesDiagnostics() {
        var snapshot = DiagnosticsSnapshot()
        XCTAssertNil(snapshot.lastButton)
        let time = Date(timeIntervalSince1970: 42)
        snapshot.recordButton(decision: .passThrough(.unknownSender), pressed: true, cgButton: 2, now: time)
        XCTAssertNil(snapshot.lastButton)
        snapshot.recordButton(decision: .handle, pressed: true, cgButton: 2, now: time)
        XCTAssertEqual(snapshot.lastButton, .b3)
        XCTAssertEqual(snapshot.lastButtonTime, time)
        snapshot.recordButton(decision: .handle, pressed: false, cgButton: 3, now: Date())
        snapshot.recordButton(decision: .handle, pressed: true, cgButton: 99, now: Date())
        XCTAssertEqual(snapshot.lastButton, .b3)
        XCTAssertEqual(snapshot.lastButtonTime, time)
    }
    @MainActor func testSequenceRunsInOrderAndCanBeCancelled() async {
        let runner = SequenceRunner()
        var seen: [Action] = []
        runner.run([.init(action: .mouseButton(1)), .init(action: .mouseButton(2))], sleeper: { _ in }, execute: { seen.append($0) })
        await runner.waitUntilFinished()
        XCTAssertEqual(seen, [.mouseButton(1), .mouseButton(2)])
        seen = []
        runner.run([.init(action: .none, delayMs: 2000), .init(action: .mouseButton(2))], sleeper: { _ in try await Task.sleep(for: .seconds(10)) }, execute: { seen.append($0) })
        runner.cancel()
        await runner.waitUntilFinished()
        XCTAssertTrue(seen.isEmpty)
    }
}
