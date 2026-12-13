import XCTest
@testable import M785Input

final class KeyHoldTests: XCTestCase {
    @MainActor func testSameKeyWithDifferentModifiersReleasesOnlyAfterLastHolder() async {
        var events: [String] = []
        let executor = ActionExecutor(keySink: { code, flags, down in events.append("\(code):\(flags):\(down)") })
        executor.key(8, flags: 1 << 20, down: true)
        executor.key(8, flags: 1 << 17, down: true)
        XCTAssertEqual(events.count, 1)
        executor.key(8, flags: 1 << 20, down: false)
        XCTAssertEqual(events.count, 1)
        executor.key(8, flags: 1 << 17, down: false)
        XCTAssertEqual(events, ["8:1048576:true", "8:1048576:false"])
    }
}
