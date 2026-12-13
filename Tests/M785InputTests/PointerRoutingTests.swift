import AppKit
import CoreGraphics
import XCTest
import M785Core
@testable import M785Input

final class PointerRoutingTests: XCTestCase {
    /// 実OSへ投稿せず、設定だけの感度変更とnativeイベントの透過を確認する。
    @MainActor private func engine(active: Bool = true) -> (InputEngine, FakePointerTransport) {
        let fake = FakePointerTransport()
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("M785-routing-test-\(UUID().uuidString)")
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let pointer = NativePointerController(transport: fake, journalURL: dir.appendingPathComponent("recovery.json"), bootID: "test")
        let engine = InputEngine(executor: ActionExecutor(keySink: { _, _, _ in }), targetServiceIDsForTesting: [10],
                                 nativePointerForTesting: pointer, nativeWithoutTapForTesting: active)
        var settings = AppSettings.defaults; settings.enabled = true; settings.profiles[0].pointer.speed = 0.25
        engine.apply(settings)
        return (engine, fake)
    }
    /// 対象も別機器も、座標/delta/flagsを倍率で書き換えない。
    @MainActor func testTargetAndOtherMouseLocationsPassThrough() throws {
        let (engine, fake) = engine(); defer { engine.stop() }
        XCTAssertEqual(fake.states[10]?.index, 49152)
        for service: Int64 in [10, 20] {
            let event = try motion(service: service)
            event.flags = [.maskShift]
            XCTAssertNotNil(engine.receive(.mouseMoved, event))
            XCTAssertEqual(event.location, CGPoint(x: 500, y: 200))
            XCTAssertEqual(event.getIntegerValueField(.mouseEventDeltaX), 7)
            XCTAssertEqual(event.flags, [.maskShift])
        }
    }
    /// 押下/drag/upを同じnative座標のまま渡し、warp位置へ合わせない。
    @MainActor func testClickAndDragKeepNativeLocations() throws {
        let (engine, _) = engine(); defer { engine.stop() }
        for type in [CGEventType.leftMouseDown, .leftMouseDragged, .leftMouseUp] {
            let event = try motion(service: 10, type: type)
            XCTAssertNotNil(engine.receive(type, event))
            XCTAssertEqual(event.location, CGPoint(x: 500, y: 200))
            XCTAssertEqual(event.type, type)
        }
    }
    /// 毎moveや自作イベントからIOKit設定を繰り返さない。
    @MainActor func testMovesAndSyntheticEventsDoNotPerformPropertyIO() throws {
        let (engine, fake) = engine(); defer { engine.stop() }
        let reads = fake.reads; let writes = fake.writes.count
        for _ in 0..<30 { _ = engine.receive(.mouseMoved, try motion(service: 10)) }
        let own = try motion(service: 10)
        own.setIntegerValueField(.eventSourceUserData, value: SyntheticEvent.marker)
        XCTAssertNotNil(engine.receive(.mouseMoved, own))
        XCTAssertEqual(fake.reads, reads); XCTAssertEqual(fake.writes.count, writes)
        XCTAssertEqual(own.location, CGPoint(x: 500, y: 200))
    }
    /// 変換停止・機器切断で戻し、新serviceで基準を取り直す。
    @MainActor func testDisableDisconnectAndStopRestoreSensitivity() {
        let (engine, fake) = engine()
        engine.devicesChanged([])
        XCTAssertEqual(fake.states[10]?.index, 196608)
        fake.states[11] = .init(index: 262144, linear: false)
        engine.devicesChanged([11])
        XCTAssertEqual(fake.states[11]?.index, 65536)
        var settings = AppSettings.defaults; settings.enabled = false
        engine.apply(settings)
        XCTAssertEqual(fake.states[11]?.index, 262144)
        engine.stop()
        XCTAssertTrue(fake.writes.allSatisfy { [UInt64(10), UInt64(11)].contains($0.0) })
    }
    /// 停止中のdiagnosticsやapplyだけでOS感度を有効にしない。
    @MainActor func testNoTapNeverAppliesSensitivity() {
        let (engine, fake) = engine(active: false); defer { engine.stop() }
        XCTAssertEqual(fake.writes.count, 0)
        _ = engine.diagnostics()
        XCTAssertEqual(fake.writes.count, 0)
    }
    /// field87はテストの未投稿fixtureだけに設定する。
    private func motion(service: Int64, type: CGEventType = .mouseMoved) throws -> CGEvent {
        let event = try XCTUnwrap(CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: CGPoint(x: 500, y: 200), mouseButton: .left))
        event.setIntegerValueField(try XCTUnwrap(CGEventField(rawValue: 87)), value: service)
        event.setIntegerValueField(.mouseEventDeltaX, value: 7)
        return event
    }
}
