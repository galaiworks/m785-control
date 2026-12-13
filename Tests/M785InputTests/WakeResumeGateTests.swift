import XCTest
@testable import M785Core
@testable import M785Input

final class WakeResumeGateTests: XCTestCase {
    /// スリープ前の有効セッションだけを1回再開し、世代を引き継ぐ。
    func testEnabledSessionResumesOnlyOnce() {
        var gate = WakeResumeGate()
        gate.prepare(enabled: true, hadTap: true, state: .running, generation: 10)
        XCTAssertEqual(gate.takeOnWake(enabled: true, generation: 10), 10)
        XCTAssertNil(gate.takeOnWake(enabled: true, generation: 10))
    }

    /// 明示停止・診断・安全停止・権限不足をスリープ復帰で覆さない。
    func testInactiveAndUnsafeSessionsNeverResume() {
        var gate = WakeResumeGate()
        for state: EngineState in [.stopped, .needsPermission([.accessibility]), .failed("stopped")] {
            gate.prepare(enabled: true, hadTap: true, state: state, generation: 1)
            XCTAssertNil(gate.takeOnWake(enabled: true, generation: 1))
        }
        gate.prepare(enabled: false, hadTap: true, state: .running, generation: 1)
        XCTAssertNil(gate.takeOnWake(enabled: true, generation: 1))
        gate.prepare(enabled: true, hadTap: false, state: .running, generation: 1)
        XCTAssertNil(gate.takeOnWake(enabled: true, generation: 1))
    }

    /// 復帰待ちや復帰Taskの間に本人が停止した場合、古い世代を取消す。
    func testExplicitStopAndGenerationChangesCancelPendingResume() {
        var gate = WakeResumeGate()
        gate.prepare(enabled: true, hadTap: true, state: .running, generation: 1)
        gate.cancel()
        XCTAssertNil(gate.takeOnWake(enabled: true, generation: 1))
        gate.prepare(enabled: true, hadTap: true, state: .running, generation: 2)
        XCTAssertNil(gate.takeOnWake(enabled: true, generation: 3))
        gate.prepare(enabled: true, hadTap: true, state: .deviceAbsent, generation: 4)
        XCTAssertNil(gate.takeOnWake(enabled: false, generation: 4))
        XCTAssertNil(gate.takeOnWake(enabled: true, generation: 4))
    }
}
