import CoreGraphics
import XCTest
@testable import M785Input

/// グローバルに投稿せず、実CGEventの修飾遷移と失敗時の所有を検査する。
final class KeyEventTransportTests: XCTestCase {
    private let command: UInt64 = 1 << 20
    private let control: UInt64 = 1 << 18

    @MainActor func testCommandShortcutHasBalancedModifierTransitions() async {
        var events: [CGEvent] = []
        let transport = KeyEventTransport(post: { events.append($0) })
        XCTAssertEqual(transport.send(code: 33, flags: command, down: true).failed, 0)
        XCTAssertEqual(transport.send(code: 33, flags: command, down: false).failed, 0)
        XCTAssertEqual(events.map { $0.getIntegerValueField(.keyboardEventKeycode) }, [55, 33, 33, 55])
        XCTAssertEqual(events.map { $0.type }, [.flagsChanged, .keyDown, .keyUp, .flagsChanged])
        XCTAssertEqual(events.map { $0.flags.rawValue & 0x1e0000 }, [command, command, command, 0])
        XCTAssertTrue(events.allSatisfy { $0.getIntegerValueField(.eventSourceUserData) == SyntheticEvent.marker })
        XCTAssertTrue(transport.unreleasedKeyCodes.isEmpty)
    }

    @MainActor func testArrowKeepsNativeIdentityButNotUnknownBits() async {
        for code: UInt16 in 123...126 {
            var events: [CGEvent] = []
            let transport = KeyEventTransport(post: { events.append($0) })
            _ = transport.send(code: code, flags: control | 0x200000, down: true)
            _ = transport.send(code: code, flags: control | 0x200000, down: false)
            let arrows = events.filter { $0.getIntegerValueField(.keyboardEventKeycode) == code }
            XCTAssertEqual(arrows.count, 2)
            XCTAssertTrue(arrows.allSatisfy { $0.flags.rawValue & 0xa00000 == 0xa00000 })
            XCTAssertTrue(arrows.allSatisfy { $0.flags.rawValue & 0x20000000 == 0 })
            XCTAssertEqual(events.first?.getIntegerValueField(.keyboardEventKeycode), 59)
            XCTAssertEqual((events.last?.flags.rawValue ?? 0) & 0x1e0000, 0)
        }
    }

    @MainActor func testOrdinaryKeyDoesNotAcquireArrowIdentity() async {
        var events: [CGEvent] = []
        let transport = KeyEventTransport(post: { events.append($0) })
        _ = transport.send(code: 13, flags: command, down: true)
        _ = transport.send(code: 13, flags: command, down: false)
        XCTAssertTrue(events.allSatisfy { $0.flags.rawValue & 0xa00000 == 0 })
        XCTAssertEqual((events.first?.flags.rawValue ?? 0) & 0xffff, 8)
    }

    @MainActor func testSharedCommandIsReleasedAfterLastKey() async {
        var events: [CGEvent] = []
        let transport = KeyEventTransport(post: { events.append($0) })
        _ = transport.send(code: 33, flags: command, down: true)
        _ = transport.send(code: 13, flags: command, down: true)
        _ = transport.send(code: 33, flags: command, down: false)
        XCTAssertEqual(events.filter { $0.type == .flagsChanged }.count, 1)
        _ = transport.send(code: 13, flags: command, down: false)
        XCTAssertEqual(events.filter { $0.type == .flagsChanged }.count, 2)
        XCTAssertTrue(transport.unreleasedKeyCodes.isEmpty)
    }

    /// 同時に作る修飾列でも、先に押した修飾の左右識別を途中で消さない。
    @MainActor func testCombinedModifiersKeepDeviceBitsUntilTheirOwnRelease() async {
        var events: [CGEvent] = []
        let transport = KeyEventTransport(post: { events.append($0) })
        _ = transport.send(code: 8, flags: command | (1 << 17), down: true)
        _ = transport.send(code: 8, flags: command | (1 << 17), down: false)
        let changes = events.filter { $0.type == .flagsChanged }
        XCTAssertEqual(changes.map { $0.getIntegerValueField(.keyboardEventKeycode) }, [56, 55, 55, 56])
        XCTAssertEqual(changes.map { $0.flags.rawValue & 0xffff }, [2, 10, 2, 0])
    }

    @MainActor func testDownCreationFailureIsAtomic() async {
        var posts = 0
        let transport = KeyEventTransport(make: { code, _, down in
            code == 13 && down ? nil : CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down)
        }, post: { _ in posts += 1 })
        let result = transport.send(code: 13, flags: command, down: true)
        XCTAssertEqual(result.posted, 0)
        XCTAssertEqual(result.failed, 1)
        XCTAssertEqual(posts, 0)
        XCTAssertTrue(transport.unreleasedKeyCodes.isEmpty)
    }

    @MainActor func testFailedUpRetainsOwnershipAndCleanupRetriesOnce() async {
        var failRelease = true
        var attempts = 0
        var events: [CGEvent] = []
        let transport = KeyEventTransport(make: { code, _, down in
            if code == 13 && !down { attempts += 1; if failRelease { return nil } }
            return CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down)
        }, post: { events.append($0) })
        _ = transport.send(code: 13, flags: command, down: true)
        XCTAssertEqual(transport.send(code: 13, flags: command, down: false).failed, 1)
        XCTAssertFalse(transport.unreleasedKeyCodes.isEmpty)
        failRelease = false
        XCTAssertEqual(transport.releaseAll().failed, 0)
        XCTAssertEqual(attempts, 2)
        let count = events.count
        _ = transport.releaseAll()
        XCTAssertEqual(events.count, count)
        XCTAssertTrue(transport.unreleasedKeyCodes.isEmpty)
    }

    @MainActor func testPersistentReleaseFailureDoesNotPretendReleasedOrLoop() async {
        var attempts = 0
        let transport = KeyEventTransport(make: { code, _, down in
            if code == 13 && !down { attempts += 1; return nil }
            return CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down)
        }, post: { _ in })
        _ = transport.send(code: 13, flags: command, down: true)
        _ = transport.send(code: 13, flags: command, down: false)
        XCTAssertEqual(transport.releaseAll().failed, 1)
        XCTAssertEqual(attempts, 2)
        _ = transport.releaseAll()
        XCTAssertEqual(attempts, 2)
        XCTAssertFalse(transport.unreleasedKeyCodes.isEmpty)
    }

    @MainActor func testCleanupBalancesAllKeysAndModifiers() async {
        var events: [CGEvent] = []
        let transport = KeyEventTransport(post: { events.append($0) })
        _ = transport.send(code: 13, flags: command, down: true)
        _ = transport.send(code: 126, flags: control | 0x200000, down: true)
        XCTAssertEqual(transport.releaseAll().failed, 0)
        XCTAssertTrue(transport.unreleasedKeyCodes.isEmpty)
        XCTAssertEqual(events.filter { $0.type == .keyDown }.count, events.filter { $0.type == .keyUp }.count)
        XCTAssertEqual((events.last?.flags.rawValue ?? 0) & 0x1e0000, 0)
    }
}
