import AppKit
import Foundation
import XCTest
@testable import M785Core
@testable import M785Input

@MainActor private final class WakeTestSession {
    var enabled = true
    var hadTap = true
    var state: EngineState = .running
    var held = 2
    var stops = 0
    var starts = 0
    weak var controller: WakeResumeController?
    func snapshot() -> WakeSessionSnapshot { .init(enabled: enabled, hadTap: hadTap, state: state) }
    func stop() {
        stops += 1; held = 0; hadTap = false; state = .stopped
        controller?.cancel()
    }
    func start() { starts += 1; hadTap = true; state = .running }
}

final class WakeResumeControllerTests: XCTestCase {
    @MainActor private func fixture() -> (NotificationCenter, WakeTestSession, WakeResumeController) {
        let center = NotificationCenter(), session = WakeTestSession()
        let controller = WakeResumeController(notificationCenter: center, snapshot: { session.snapshot() },
                                              stop: { session.stop() }, start: { session.start() })
        session.controller = controller
        return (center, session, controller)
    }

    /// 通知の実接続を通し、保持を解放してからwake一回だけ遅延再開する。
    @MainActor func testSleepReleasesHeldInputAndWakeRestartsOnlyOnce() async {
        let (center, session, controller) = fixture()
        defer { controller.cancel() }
        center.post(name: NSWorkspace.willSleepNotification, object: nil)
        XCTAssertEqual(session.held, 0)
        XCTAssertEqual(session.stops, 1)
        center.post(name: NSWorkspace.didWakeNotification, object: nil)
        XCTAssertEqual(session.starts, 0)
        for _ in 0..<100 where session.starts == 0 { await Task.yield() }
        XCTAssertEqual(session.starts, 1)
        center.post(name: NSWorkspace.didWakeNotification, object: nil)
        for _ in 0..<10 { await Task.yield() }
        XCTAssertEqual(session.starts, 1)
    }

    /// sleep後に本人が停止した場合は、wake通知で動作を再開しない。
    @MainActor func testExplicitStopBeforeWakeCancelsResume() async {
        let (center, session, controller) = fixture()
        defer { controller.cancel() }
        center.post(name: NSWorkspace.willSleepNotification, object: nil)
        session.stop()
        center.post(name: NSWorkspace.didWakeNotification, object: nil)
        for _ in 0..<100 { await Task.yield() }
        XCTAssertEqual(session.starts, 0)
        XCTAssertEqual(session.held, 0)
    }

    /// wakeでTaskを予約済みでも、実行前のstop/apply(false)が優先される。
    @MainActor func testStopAndApplyOffCancelAlreadyQueuedWakeTask() async {
        for disable in [false, true] {
            let (center, session, controller) = fixture()
            center.post(name: NSWorkspace.willSleepNotification, object: nil)
            center.post(name: NSWorkspace.didWakeNotification, object: nil)
            if disable { session.enabled = false }
            controller.cancel()
            for _ in 0..<100 { await Task.yield() }
            XCTAssertEqual(session.starts, 0)
            XCTAssertEqual(session.held, 0)
        }
    }

    /// 診断・失敗・権限不足は通知を経由しても再開候補にしない。
    @MainActor func testUnsafeAndReadOnlySessionsStayStopped() async {
        for state: EngineState in [.stopped, .failed("safety stop"), .needsPermission([.inputMonitoring]), .running] {
            let (center, session, controller) = fixture()
            session.state = state
            if state == .running { session.enabled = false }
            center.post(name: NSWorkspace.willSleepNotification, object: nil)
            center.post(name: NSWorkspace.didWakeNotification, object: nil)
            for _ in 0..<100 { await Task.yield() }
            XCTAssertEqual(session.starts, 0)
            controller.cancel()
        }
    }
}
