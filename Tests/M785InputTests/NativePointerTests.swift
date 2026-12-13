import Foundation
import XCTest
@testable import M785Input

@MainActor final class FakePointerTransport: NativePointerTransport {
    var states: [UInt64: NativePointerState] = [10: .init(index: 196608, linear: false)]
    var writes: [(UInt64, Int64, Int64)] = []
    var reads = 0
    var readError = false
    var failBefore = 0
    var failAfter = 0
    var beforeWrite: (() throws -> Void)?
    func read(_ id: UInt64) throws -> NativePointerState? {
        reads += 1
        if readError { throw NativePointerError.unavailable }
        return states[id]
    }
    func write(_ id: UInt64, expected: Int64, desired: Int64) throws {
        try beforeWrite?()
        guard states[id] == NativePointerState(index: expected, linear: false) else { throw NativePointerError.conflict }
        writes.append((id, expected, desired))
        if failBefore > 0 { failBefore -= 1; throw NativePointerError.writeFailed }
        states[id] = .init(index: desired, linear: false)
        if failAfter > 0 { failAfter -= 1; throw NativePointerError.writeFailed }
    }
}

final class NativePointerTests: XCTestCase {
    @MainActor func testReadFailurePreservesRecoveryButConfirmedDisconnectClearsIt() throws {
        let (controller, transport, url) = setup()
        controller.update(ids: [10], gain: 0.25, enabled: true)
        let before = try Data(contentsOf: url)
        transport.readError = true
        controller.restoreAll()
        XCTAssertTrue(controller.hasFailure)
        XCTAssertEqual(try Data(contentsOf: url), before)
        transport.readError = false; transport.states.removeValue(forKey: 10)
        let restarted = NativePointerController(transport: transport, journalURL: url, bootID: "boot-A")
        restarted.restoreAll()
        let saved = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        XCTAssertEqual((saved["leases"] as? [Any])?.count, 0)
        XCTAssertFalse(restarted.hasFailure)
    }
    @MainActor func testTinyPositiveIndexDoesNotRoundIntoSpecialZeroMode() {
        let transport = FakePointerTransport(); transport.states[10] = .init(index: 1, linear: false)
        let (controller, _, _) = setup(transport)
        controller.update(ids: [10], gain: 0.10, enabled: true)
        XCTAssertEqual(transport.writes.count, 0)
        XCTAssertTrue(controller.hasFailure)
    }
    @MainActor func testOversizedRecoveryFileIsRejectedAndPreserved() throws {
        let (_, transport, url) = setup()
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = Data(repeating: 65, count: 8192); try data.write(to: url)
        let controller = NativePointerController(transport: transport, journalURL: url, bootID: "boot-A")
        controller.update(ids: [10], gain: 0.1, enabled: true)
        XCTAssertTrue(controller.hasFailure); XCTAssertEqual(transport.writes.count, 0)
        XCTAssertEqual(try Data(contentsOf: url), data)
    }
    @MainActor func testZeroOwnedValueInRecoveryJournalIsRejected() throws {
        let (_, transport, url) = setup()
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let object: [String: Any] = ["version": 1, "bootID": "boot-A", "leases": [["id": 10, "original": 196608, "applied": 0, "previous": 0]]]
        try JSONSerialization.data(withJSONObject: object).write(to: url)
        let controller = NativePointerController(transport: transport, journalURL: url, bootID: "boot-A")
        controller.update(ids: [10], gain: 1, enabled: true)
        XCTAssertTrue(controller.hasFailure); XCTAssertEqual(transport.writes.count, 0)
    }
    @MainActor func testNewSensitivityEndpointsUseOriginalNativeIndex() {
        let (controller, transport, _) = setup()
        controller.update(ids: [10], gain: 0.10, enabled: true)
        XCTAssertEqual(transport.states[10]?.index, 19661)
        controller.update(ids: [10], gain: 2.00, enabled: true)
        XCTAssertEqual(transport.states[10]?.index, 393216)
        controller.restoreAll()
        XCTAssertEqual(transport.states[10]?.index, 196608)
    }
    @MainActor func testUnrepresentableNativeIndexIsReportedWithoutClamping() {
        let transport = FakePointerTransport(); transport.states[10] = .init(index: 20 * 65536, linear: false)
        let (controller, _, _) = setup(transport)
        controller.update(ids: [10], gain: 2.00, enabled: true)
        XCTAssertEqual(transport.writes.count, 0)
        XCTAssertTrue(controller.hasFailure)
    }
    @MainActor private func setup(_ transport: FakePointerTransport = .init()) -> (NativePointerController, FakePointerTransport, URL) {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("M785-native-test-\(UUID().uuidString)")
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("recovery.json")
        return (NativePointerController(transport: transport, journalURL: url, bootID: "boot-A"), transport, url)
    }
    /// 元indexを基準に計算し、設定変更で係数を重ね掛けしない。
    @MainActor func testGainChangesAlwaysUseOriginalIndex() {
        let (controller, transport, _) = setup()
        controller.update(ids: [10], gain: 0.25, enabled: true)
        XCTAssertEqual(transport.states[10]?.index, 49152)
        controller.update(ids: [10], gain: 0.5, enabled: true)
        XCTAssertEqual(transport.states[10]?.index, 98304)
        controller.update(ids: [10], gain: 1, enabled: true)
        XCTAssertEqual(transport.states[10]?.index, 196608)
        XCTAssertFalse(controller.hasFailure)
    }
    @MainActor func testUnchangedGainDoesNotWriteAgain() {
        let (controller, transport, _) = setup()
        controller.update(ids: [10], gain: 0.25, enabled: true)
        for _ in 0..<20 { controller.update(ids: [10], gain: 0.25, enabled: true) }
        XCTAssertEqual(transport.writes.count, 1)
    }
    @MainActor func testDisabledAndStopRestoreOnlyOwnedDevice() {
        let (controller, transport, _) = setup()
        transport.states[20] = .init(index: 65536, linear: false)
        controller.update(ids: [10], gain: 0.25, enabled: true)
        controller.update(ids: [10], gain: 0.25, enabled: false)
        XCTAssertEqual(transport.states[10]?.index, 196608)
        XCTAssertEqual(transport.states[20]?.index, 65536)
        XCTAssertTrue(transport.writes.allSatisfy { $0.0 == 10 })
    }
    @MainActor func testWriteAheadJournalExistsBeforeOSWrite() throws {
        let (controller, transport, url) = setup()
        var observed = false
        transport.beforeWrite = {
            let data = try Data(contentsOf: url)
            let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
            let leases = try XCTUnwrap(object["leases"] as? [[String: Any]])
            XCTAssertEqual(leases.first?["original"] as? Int, 196608)
            XCTAssertEqual(leases.first?["applied"] as? Int, 49152)
            observed = true
        }
        controller.update(ids: [10], gain: 0.25, enabled: true)
        XCTAssertTrue(observed)
    }
    @MainActor func testRestartRecoversSameBootLease() {
        let (controller, transport, url) = setup()
        controller.update(ids: [10], gain: 0.25, enabled: true)
        let restarted = NativePointerController(transport: transport, journalURL: url, bootID: "boot-A")
        restarted.restoreAll()
        XCTAssertEqual(transport.states[10]?.index, 196608)
        XCTAssertFalse(restarted.hasFailure)
    }
    @MainActor func testDifferentBootDoesNotReuseRegistryID() {
        let (controller, transport, url) = setup()
        controller.update(ids: [10], gain: 0.25, enabled: true)
        transport.states[10] = .init(index: 100000, linear: false)
        let restarted = NativePointerController(transport: transport, journalURL: url, bootID: "boot-B")
        let count = transport.writes.count
        restarted.restoreAll()
        XCTAssertEqual(transport.writes.count, count)
        XCTAssertEqual(transport.states[10]?.index, 100000)
    }
    @MainActor func testExternalChangeIsNotOverwrittenOrRetriedAutomatically() {
        let (controller, transport, _) = setup()
        controller.update(ids: [10], gain: 0.25, enabled: true)
        transport.states[10] = .init(index: 100000, linear: false)
        let count = transport.writes.count
        controller.update(ids: [10], gain: 0.5, enabled: true)
        for _ in 0..<5 { controller.restoreAll(); controller.update(ids: [10], gain: 0.25, enabled: true) }
        XCTAssertEqual(transport.writes.count, count)
        XCTAssertEqual(transport.states[10]?.index, 100000)
        XCTAssertTrue(controller.hasFailure)
    }
    @MainActor func testPartialWriteIsRestoredAndRequiresExplicitRetry() {
        let (controller, transport, _) = setup()
        transport.failAfter = 1
        controller.update(ids: [10], gain: 0.25, enabled: true)
        XCTAssertEqual(transport.states[10]?.index, 196608)
        XCTAssertTrue(controller.hasFailure)
        let count = transport.writes.count
        controller.update(ids: [10], gain: 0.25, enabled: true)
        XCTAssertEqual(transport.writes.count, count)
        controller.update(ids: [10], gain: 0.25, enabled: true, explicit: true)
        XCTAssertEqual(transport.states[10]?.index, 49152)
        XCTAssertFalse(controller.hasFailure)
    }
    @MainActor func testFailedSecondSettingRestoresPreviousOwnedValue() {
        let (controller, transport, _) = setup()
        controller.update(ids: [10], gain: 0.25, enabled: true)
        transport.failBefore = 1
        controller.update(ids: [10], gain: 0.5, enabled: true)
        XCTAssertEqual(transport.states[10]?.index, 196608)
        XCTAssertTrue(controller.hasFailure)
    }
    @MainActor func testReconnectCapturesNewBaselineAndDoesNotFollowOldID() {
        let (controller, transport, _) = setup()
        controller.update(ids: [10], gain: 0.25, enabled: true)
        transport.states.removeValue(forKey: 10)
        transport.states[11] = .init(index: 262144, linear: false)
        controller.update(ids: [11], gain: 0.5, enabled: true)
        XCTAssertEqual(transport.states[11]?.index, 131072)
        controller.restoreAll()
        XCTAssertEqual(transport.states[11]?.index, 262144)
    }
    @MainActor func testUnsupportedZeroNegativeAndLinearModesNeverWrite() {
        for state in [NativePointerState(index: 0, linear: false), .init(index: -65536, linear: false), .init(index: 196608, linear: true)] {
            let transport = FakePointerTransport(); transport.states[10] = state
            let (controller, _, _) = setup(transport)
            controller.update(ids: [10], gain: 0.25, enabled: true)
            XCTAssertEqual(transport.writes.count, 0)
            XCTAssertEqual(transport.states[10], state)
            XCTAssertTrue(controller.hasFailure)
        }
    }
    @MainActor func testInvalidGainRestoresPriorSetting() {
        let (controller, transport, _) = setup()
        controller.update(ids: [10], gain: 0.25, enabled: true)
        controller.update(ids: [10], gain: .nan, enabled: true)
        XCTAssertEqual(transport.states[10]?.index, 196608)
        XCTAssertTrue(controller.hasFailure)
    }
    @MainActor func testCorruptJournalCannotWriteOS() throws {
        let (_, transport, url) = setup()
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("broken".utf8).write(to: url)
        let controller = NativePointerController(transport: transport, journalURL: url, bootID: "boot-A")
        controller.update(ids: [10], gain: 0.25, enabled: true)
        XCTAssertTrue(controller.hasFailure); XCTAssertEqual(transport.writes.count, 0)
    }
    @MainActor func testJournalWriteFailurePreventsOSWrite() throws {
        let (_, transport, url) = setup()
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("file".utf8).write(to: url)
        let controller = NativePointerController(transport: transport, journalURL: url.appendingPathComponent("child.json"), bootID: "boot-A")
        controller.update(ids: [10], gain: 0.25, enabled: true)
        XCTAssertTrue(controller.hasFailure); XCTAssertEqual(transport.writes.count, 0)
    }
    @MainActor func testTooManyTargetsNeverWrites() {
        let (controller, transport, _) = setup()
        controller.update(ids: [1, 2, 3, 4, 10], gain: 0.25, enabled: true)
        XCTAssertTrue(controller.hasFailure); XCTAssertEqual(transport.writes.count, 0)
    }
}
