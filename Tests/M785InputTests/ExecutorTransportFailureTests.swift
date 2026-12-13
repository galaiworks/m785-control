import CoreGraphics
import XCTest
@testable import M785Input

final class ExecutorTransportFailureTests: XCTestCase {
    /// Downの生成失敗を成功ログや論理保持にしない。
    @MainActor func testFailedDownCanBeRetriedAsNewPressWithoutPhantomHold() async {
        var fail = true
        var events: [CGEvent] = []
        var successfulMessages = 0
        var failedMessages = 0
        let transport = KeyEventTransport(make: { code, _, down in
            if fail && code == 13 { return nil }
            return CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down)
        }, post: { events.append($0) })
        let executor = ActionExecutor(transport: transport)
        executor.onMessage = { message in
            if case .key = message { successfulMessages += 1 }
            if case .keyPostFailed = message { failedMessages += 1 }
        }
        executor.key(13, flags: 1 << 20, down: true)
        XCTAssertTrue(events.isEmpty)
        XCTAssertEqual(successfulMessages, 0)
        XCTAssertEqual(failedMessages, 1)
        XCTAssertEqual(executor.outstandingActionCount, 0)
        fail = false
        executor.key(13, flags: 1 << 20, down: true)
        executor.key(13, flags: 1 << 20, down: false)
        XCTAssertEqual(events.count, 4)
        XCTAssertEqual(successfulMessages, 2)
        XCTAssertEqual(executor.outstandingActionCount, 0)
    }

    /// cleanupの解放試行を二重に行わない。
    @MainActor func testExecutorCleanupRetriesFailedUpOnlyOnce() async {
        var attempts = 0
        let transport = KeyEventTransport(make: { code, _, down in
            if code == 13 && !down { attempts += 1; return nil }
            return CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down)
        }, post: { _ in })
        let executor = ActionExecutor(transport: transport)
        executor.key(13, flags: 1 << 20, down: true)
        executor.key(13, flags: 1 << 20, down: false)
        XCTAssertEqual(executor.outstandingActionCount, 1)
        executor.releaseAll()
        executor.releaseAll()
        XCTAssertEqual(attempts, 2)
        XCTAssertFalse(executor.unreleasedKeyCodes.isEmpty)
        XCTAssertEqual(executor.outstandingActionCount, 1)
    }
}
