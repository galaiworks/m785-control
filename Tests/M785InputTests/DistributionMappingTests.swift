import CoreGraphics
import XCTest
@testable import M785Core
@testable import M785Input

final class DistributionMappingTests: XCTestCase {
    /// 実測キー形式から初期設定を解決し、手前は戻る・奥は閉じるの送信先になる。
    @MainActor func testObservedSideKeysResolveToBackAndCloseWithoutPostingToOS() throws {
        let settings = AppSettings.defaults
        let global = ProfileResolver.resolve(settings: settings, bundleID: "example.browser")
        var sent: [(UInt16, UInt64, Bool)] = []
        let executor = ActionExecutor(keySink: { sent.append(($0, $1, $2)) })
        for code: UInt16 in [123, 124] {
            let event = try XCTUnwrap(CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: true))
            let input = try XCTUnwrap(KeyboardButtonInput.decode(.keyDown, event: event, decision: .handle))
            let action = try XCTUnwrap(global.buttons[input.button])
            executor.pulse(action, at: .zero)
        }
        XCTAssertEqual(sent.map(\.0), [33, 33, 13, 13])
        XCTAssertEqual(sent.map(\.1), Array(repeating: UInt64(1 << 20), count: 4))
        XCTAssertEqual(sent.map(\.2), [true, false, true, false])
    }
}
