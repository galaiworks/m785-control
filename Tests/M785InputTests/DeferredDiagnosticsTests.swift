import Foundation
import XCTest
@testable import M785Core
@testable import M785Input

final class DeferredDiagnosticsTests: XCTestCase {
    @MainActor func testBufferKeepsLatest200InOrderAndCountsDiscardedEntries() {
        L10n.testLock.lock()
        defer { L10n.testLock.unlock() }
        var buffer = DeferredDiagnosticsBuffer()
        for number in 0..<205 {
            buffer.append(.tap, .button(number), at: Date(timeIntervalSince1970: Double(number)))
        }
        XCTAssertEqual(buffer.count, 200)
        XCTAssertEqual(buffer.discardedCount, 5)
        let events = buffer.drain()
        XCTAssertEqual(events.count, 200)
        XCTAssertEqual(events.first?.time.timeIntervalSince1970, 5)
        XCTAssertEqual(events.last?.time.timeIntervalSince1970, 204)
        XCTAssertEqual(Set(events.map(\.id)).count, 200)
        XCTAssertEqual(buffer.count, 0)
        XCTAssertTrue(buffer.drain().isEmpty)
    }

    @MainActor func testFormattingWaitsUntilDrainAndHistoryThenStaysInItsLanguage() throws {
        L10n.testLock.lock()
        let original = L10n.language
        defer { L10n.setLanguage(original); L10n.testLock.unlock() }
        L10n.setLanguage(.ja)
        var buffer = DeferredDiagnosticsBuffer()
        buffer.append(.action, .sideButton(button: 4, front: "com.example.app", profile: "My Profile",
                                          isCanonicalGlobal: false, action: .systemAction(.back), repeated: false))
        L10n.setLanguage(.en)
        let event = try XCTUnwrap(buffer.drain().first)
        XCTAssertTrue(event.summary.contains("Back"))
        XCTAssertTrue(event.summary.contains("My Profile"))
        let frozen = event.summary
        L10n.setLanguage(.ja)
        XCTAssertEqual(event.summary, frozen)
    }

    @MainActor func testOnlyTheCanonicalGlobalProfileNameIsTranslatedInDiagnostics() throws {
        L10n.testLock.lock()
        let original = L10n.language
        defer { L10n.setLanguage(original); L10n.testLock.unlock() }
        L10n.setLanguage(.en)
        var buffer = DeferredDiagnosticsBuffer()
        buffer.append(.action, .sideButton(button: 4, front: nil, profile: "すべてのアプリ", isCanonicalGlobal: true,
                                          action: .none, repeated: false))
        buffer.append(.action, .sideButton(button: 4, front: nil, profile: "すべてのアプリ", isCanonicalGlobal: false,
                                          action: .none, repeated: false))
        let events = buffer.drain()
        XCTAssertTrue(events[0].summary.contains(L10n.text("すべてのアプリ")))
        XCTAssertFalse(events[0].summary.contains("すべてのアプリ"))
        XCTAssertTrue(events[1].summary.contains("すべてのアプリ"))
    }
}
