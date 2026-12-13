import CoreGraphics
import Foundation
import XCTest
import M785Core
@testable import M785Input

final class ScrollEventTests: XCTestCase {
    private let vertical: [CGEventField] = [.scrollWheelEventDeltaAxis1, .scrollWheelEventPointDeltaAxis1, .scrollWheelEventFixedPtDeltaAxis1]
    private let horizontal: [CGEventField] = [.scrollWheelEventDeltaAxis2, .scrollWheelEventPointDeltaAxis2, .scrollWheelEventFixedPtDeltaAxis2]

    /// 実CoreGraphicsの表現間更新を通し、上下の反転を全表現で1回だけ適用する。
    @MainActor func testVerticalInversionUsesOriginalValuesForAllRepresentations() throws {
        for units in [CGScrollEventUnit.line, .pixel] {
            for direction: Int32 in [1, -1] {
                try check(units: units, direction: direction, settings: .init(invertVertical: true, speed: 3))
            }
        }
    }

    /// 横だけの反転で縦方向に副作用を作らない。
    @MainActor func testHorizontalInversionDoesNotInvertVertical() throws {
        for units in [CGScrollEventUnit.line, .pixel] {
            try check(units: units, settings: .init(invertHorizontal: true, speed: 3))
        }
    }

    /// 斜めスクロールでも縦横を独立に反転する。
    @MainActor func testBothAxesInvertOnce() throws {
        for units in [CGScrollEventUnit.line, .pixel] {
            try check(units: units, settings: .init(invertVertical: true, invertHorizontal: true, speed: 3))
        }
    }

    /// 反転なしの速度変更もpoint/fixedへ重ね掛けしない。
    @MainActor func testSpeedWithoutInversionIsAppliedOnce() throws {
        for units in [CGScrollEventUnit.line, .pixel] {
            try check(units: units, settings: .init(speed: 3))
        }
    }

    /// 小さい倍率でも元のpoint/fixedをline丸めで失わない。
    @MainActor func testFractionalSpeedRetainsOriginalPixelAndFixedInputs() throws {
        for units in [CGScrollEventUnit.line, .pixel] {
            try check(units: units, settings: .init(invertVertical: true, speed: 0.5))
        }
    }

    /// 通常倍率ではすべての表現とメタデータをそのまま保持する。
    @MainActor func testNeutralSettingsPreserveRepresentations() throws {
        for units in [CGScrollEventUnit.line, .pixel] {
            try check(units: units, settings: .init())
        }
    }

    /// 他機器・送信元0・自作・変換無効の入力を、OS投稿なしで透過確認する。
    @MainActor func testUnrelatedAndDisabledScrollEventsRemainUnmodified() throws {
        for (sender, synthetic, enabled, ids): (Int64, Bool, Bool, Set<UInt64>) in [
            (20, false, true, [10]), (0, false, true, [10]),
            (10, true, true, [10]), (10, false, false, [10]), (10, false, true, [])
        ] {
            let engine = engine(.init(invertVertical: true, invertHorizontal: true, speed: 3), enabled: enabled, ids: ids)
            defer { engine.stop() }
            let event = try event(units: .pixel, sender: sender)
            if synthetic { event.setIntegerValueField(.eventSourceUserData, value: SyntheticEvent.marker) }
            let original = values(event)
            XCTAssertNotNil(engine.receive(.scrollWheel, event))
            XCTAssertEqual(values(event), original)
        }
    }

    /// 指定したプロファイルだけを使い、実HID・tap・キー投稿を持たないengineを用意する。
    @MainActor private func engine(_ scroll: ScrollSettings, enabled: Bool = true, ids: Set<UInt64> = [10]) -> InputEngine {
        let engine = InputEngine(executor: ActionExecutor(keySink: { _, _, _ in }), targetServiceIDsForTesting: ids)
        engine.apply(.init(enabled: enabled, profiles: [.init(name: "scroll test", scroll: scroll)]))
        return engine
    }

    /// メモリ内の未投稿fixtureにだけ対象senderを付ける。
    private func event(units: CGScrollEventUnit, direction: Int32 = 1, sender: Int64 = 10) throws -> CGEvent {
        let event = try XCTUnwrap(CGEvent(scrollWheelEvent2Source: nil, units: units, wheelCount: 2,
                                         wheel1: 4 * direction, wheel2: -2 * direction, wheel3: 0))
        event.setIntegerValueField(try XCTUnwrap(CGEventField(rawValue: 87)), value: sender)
        event.flags = [.maskShift]
        event.location = .init(x: 123, y: 456)
        event.timestamp = 123456789
        return event
    }

    /// 縦横それぞれline/point/fixedの全6表現を読み取る。
    private func values(_ event: CGEvent) -> [Double] {
        (vertical + horizontal).map { event.getDoubleValueField($0) }
    }

    /// 変換前の実値を期待値の基準とし、OSの整数/Q16表現だけ丸め誤差を認める。
    @MainActor private func check(units: CGScrollEventUnit, direction: Int32 = 1, settings: ScrollSettings,
                                  file: StaticString = #filePath, line: UInt = #line) throws {
        let engine = engine(settings); defer { engine.stop() }
        let event = try event(units: units, direction: direction)
        let original = values(event), flags = event.flags, location = event.location, timestamp = event.timestamp
        XCTAssertNotNil(engine.receive(.scrollWheel, event), file: file, line: line)
        let actual = values(event)
        for index in actual.indices {
            let reversed = index < 3 ? settings.invertVertical : settings.invertHorizontal
            let expected = original[index] * settings.speed * (reversed ? -1 : 1)
            let tolerance = index % 3 == 2 ? 1.0 / 65536 : 0.500001
            XCTAssertEqual(actual[index], expected, accuracy: tolerance,
                           "units=\(units.rawValue) field=\(index)", file: file, line: line)
        }
        XCTAssertEqual(event.flags, flags, file: file, line: line)
        XCTAssertEqual(event.location, location, file: file, line: line)
        XCTAssertEqual(event.timestamp, timestamp, file: file, line: line)
        XCTAssertEqual(SenderIDReader.read(event), 10, file: file, line: line)
    }
}
