import XCTest
@testable import M785Input

final class DeferredLaunchTests: XCTestCase {
    /// ファイル検査と起動要求は、tapの同期呼出しから戻った後にだけ実行する。
    @MainActor func testApplicationAndLaunchpadRequestsAreDeferred() async {
        var paths: [String?] = []
        let executor = ActionExecutor(appLauncher: { paths.append($0) })
        executor.pulse(.launchApp(path: "/Example.app"), at: .zero)
        executor.pulse(.systemAction(.launchpad), at: .zero)
        XCTAssertTrue(paths.isEmpty)
        for _ in 0..<100 where paths.count < 2 { await Task.yield() }
        XCTAssertEqual(paths.count, 2)
        XCTAssertTrue(paths.contains { $0 == "/Example.app" })
        XCTAssertTrue(paths.contains { $0 == nil })
    }

    /// 停止を挟んだ未実行起動を破棄し、その後の新しい要求だけを許す。
    @MainActor func testStoppingDiscardsPendingLaunchesWithoutBlockingNewRequests() async {
        var paths: [String?] = []
        let executor = ActionExecutor(appLauncher: { paths.append($0) })
        executor.pulse(.launchApp(path: "/Cancelled.app"), at: .zero)
        executor.releaseAll()
        executor.pulse(.launchApp(path: "/New.app"), at: .zero)
        for _ in 0..<100 { await Task.yield() }
        XCTAssertEqual(paths.compactMap { $0 }, ["/New.app"])
    }
}
