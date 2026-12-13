import CoreGraphics
import XCTest
@testable import M785Input

final class ArrowKeyTests: XCTestCase {
    /// 矢印でも最初の修飾を維持し、最後の所有者が離した時だけ解放する。
    @MainActor func testSharedArrowKeyRetainsFirstModifiersUntilLastRelease() {
        var events: [String] = []
        let executor = ActionExecutor(keySink: { code, flags, down in events.append("\(code):\(flags):\(down)") })
        executor.key(126, flags: 1 << 18, down: true)
        executor.key(126, flags: 1 << 20, down: true)
        executor.key(126, flags: 1 << 18, down: false)
        XCTAssertEqual(events.count, 1)
        executor.key(126, flags: 1 << 20, down: false)
        XCTAssertEqual(events, ["126:2359296:true", "126:2359296:false"])
    }

    /// Mission Controlへ送る上下矢印はmacOSの矢印識別ビットを保持する。
    @MainActor func testMissionControlSendsArrowIdentityOnBothKeyPhases() {
        var events: [String] = []
        let executor = ActionExecutor(keySink: { code, flags, down in events.append("\(code):\(flags):\(down)") })
        executor.pulse(.systemAction(.missionControl), at: .zero)
        let flags = CGEventFlags.maskControl.rawValue | CGEventFlags.maskNumericPad.rawValue
        XCTAssertEqual(events, ["126:\(flags):true", "126:\(flags):false"])
    }

    /// 四方向のショートカットでも押下と解放を同じフラグで対にする。
    @MainActor func testAllArrowKeyCombinationsCarryTheirIdentity() {
        var events: [(UInt16, UInt64, Bool)] = []
        let executor = ActionExecutor(keySink: { events.append(($0, $1, $2)) })
        for code: UInt16 in 123...126 {
            executor.pulse(.keyCombo(keyCode: code, modifiers: CGEventFlags.maskCommand.rawValue), at: .zero)
        }
        XCTAssertEqual(events.count, 8)
        for event in events {
            XCTAssertEqual(event.1, CGEventFlags.maskCommand.rawValue | CGEventFlags.maskNumericPad.rawValue)
        }
        for index in stride(from: 0, to: events.count, by: 2) {
            XCTAssertEqual(events[index].0, events[index + 1].0)
            XCTAssertTrue(events[index].2)
            XCTAssertFalse(events[index + 1].2)
        }
    }

    /// 戻る・閉じる・削除など通常キーには矢印用のビットを付けない。
    @MainActor func testOrdinaryKeysKeepTheirExistingModifiers() {
        var events: [(UInt16, UInt64)] = []
        let executor = ActionExecutor(keySink: { code, flags, _ in events.append((code, flags)) })
        executor.pulse(.systemAction(.back), at: .zero)
        executor.pulse(.keyCombo(keyCode: 13, modifiers: CGEventFlags.maskCommand.rawValue), at: .zero)
        executor.pulse(.keyCombo(keyCode: 51, modifiers: 0), at: .zero)
        XCTAssertEqual(events.map(\.0), [33, 33, 13, 13, 51, 51])
        XCTAssertEqual(events.map(\.1), [1 << 20, 1 << 20, 1 << 20, 1 << 20, 0, 0])
    }
}
