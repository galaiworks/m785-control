import CoreGraphics
import Foundation
import XCTest
@testable import M785Input

final class PointerMotionTests: XCTestCase {
    /// 古い絶対座標を再補正せず、実カーソル更新境界へ移動先を渡す。
    @MainActor func testMovementUpdatesPhysicalCursorInsteadOfOnlyEventFields() throws {
        var warps: [CGPoint] = []
        let controller = PointerMotionController(warp: { warps.append($0); return true },
                                                displayRects: { [CGRect(x: 0, y: 0, width: 1000, height: 1000)] })
        let owner = PointerOwner(serviceID: 10, profileID: UUID(), gain: 0.5)
        let anchor = try event(at: CGPoint(x: 100, y: 100), dx: 4, dy: 0)
        XCTAssertEqual(controller.move(anchor, owner: owner), .anchored)
        XCTAssertEqual(anchor.location, CGPoint(x: 100, y: 100))
        XCTAssertTrue(warps.isEmpty)
        let queued = try event(at: CGPoint(x: 500, y: 500), dx: 4, dy: 0)
        XCTAssertEqual(controller.move(queued, owner: owner), .transformed)
        XCTAssertEqual(warps, [CGPoint(x: 102, y: 100)])
        XCTAssertEqual(queued.location, CGPoint(x: 102, y: 100))
    }

    /// 0.25倍の小さい正負入力を、座標にも整数deltaにも欠落なく積算する。
    @MainActor func testFractionalPositiveAndNegativeMotionAccumulates() throws {
        let controller = PointerMotionController(warp: { _ in true }, displayRects: { [CGRect(x: 0, y: 0, width: 1000, height: 1000)] })
        let owner = PointerOwner(serviceID: 10, profileID: UUID(), gain: 0.25)
        _ = controller.move(try event(at: CGPoint(x: 100, y: 100), dx: 0, dy: 0), owner: owner)
        var positive: Int64 = 0, negative: Int64 = 0
        for _ in 0..<4 {
            let input = try event(at: CGPoint(x: 900, y: 900), dx: 1, dy: 0)
            XCTAssertEqual(controller.move(input, owner: owner), .transformed)
            positive += input.getIntegerValueField(.mouseEventDeltaX)
        }
        XCTAssertEqual(controller.position, CGPoint(x: 101, y: 100))
        for _ in 0..<4 {
            let input = try event(at: CGPoint(x: 900, y: 900), dx: -1, dy: 0)
            _ = controller.move(input, owner: owner)
            negative += input.getIntegerValueField(.mouseEventDeltaX)
        }
        XCTAssertEqual(controller.position, CGPoint(x: 100, y: 100))
        XCTAssertEqual(positive, 1); XCTAssertEqual(negative, -1)
    }

    /// warp反映前後の絶対座標が混ざっても、同じ元delta列の結果は変わらない。
    @MainActor func testQueuedAbsoluteLocationsAreNotMultipliedAgain() throws {
        func outputs(_ locations: [CGFloat]) throws -> [CGPoint] {
            var points: [CGPoint] = []
            let c = PointerMotionController(warp: { points.append($0); return true }, displayRects: { [CGRect(x: 0, y: 0, width: 1000, height: 1000)] })
            let owner = PointerOwner(serviceID: 10, profileID: UUID(), gain: 0.5)
            _ = c.move(try event(at: CGPoint(x: 100, y: 100), dx: 0, dy: 0), owner: owner)
            for x in locations { _ = c.move(try event(at: CGPoint(x: x, y: 100), dx: 4, dy: 0), owner: owner) }
            return points
        }
        XCTAssertEqual(try outputs([104, 108, 112]), try outputs([102, 104, 106]))
        XCTAssertEqual(try outputs([900, 500, 20]), [CGPoint(x: 102, y: 100), CGPoint(x: 104, y: 100), CGPoint(x: 106, y: 100)])
    }

    /// 他機器・profile・gain変更で、過去の位置へジャンプしない。
    @MainActor func testResetAndOwnerChangesRequireNewAnchor() throws {
        var warps: [CGPoint] = []
        let c = PointerMotionController(warp: { warps.append($0); return true }, displayRects: { [CGRect(x: 0, y: 0, width: 1000, height: 1000)] })
        let profile = UUID(), first = PointerOwner(serviceID: 10, profileID: UUID(), gain: 0.5)
        _ = c.move(try event(at: CGPoint(x: 100, y: 100), dx: 0, dy: 0), owner: first)
        _ = c.move(try event(at: CGPoint(x: 104, y: 100), dx: 4, dy: 0), owner: first)
        c.reset(allowRetry: false)
        XCTAssertEqual(c.move(try event(at: CGPoint(x: 300, y: 100), dx: 4, dy: 0), owner: first), .anchored)
        let other = PointerOwner(serviceID: 20, profileID: profile, gain: 0.5)
        XCTAssertEqual(c.move(try event(at: CGPoint(x: 500, y: 100), dx: 4, dy: 0), owner: other), .anchored)
        let changed = PointerOwner(serviceID: 20, profileID: UUID(), gain: 0.25)
        XCTAssertEqual(c.move(try event(at: CGPoint(x: 700, y: 100), dx: 4, dy: 0), owner: changed), .anchored)
        XCTAssertEqual(warps, [CGPoint(x: 102, y: 100)])
    }

    /// 倍率1は元イベントを変更せず、補正状態も残さない。
    @MainActor func testNeutralGainDoesNotWarpOrAlterFields() throws {
        var calls = 0
        let c = PointerMotionController(warp: { _ in calls += 1; return true }, displayRects: { [CGRect(x: 0, y: 0, width: 1000, height: 1000)] })
        let input = try event(at: CGPoint(x: 100, y: 200), dx: 7, dy: -9)
        input.flags = [.maskShift]
        XCTAssertEqual(c.move(input, owner: .init(serviceID: 10, profileID: UUID(), gain: 1)), .passthrough)
        XCTAssertEqual(input.location, CGPoint(x: 100, y: 200))
        XCTAssertEqual(input.getIntegerValueField(.mouseEventDeltaX), 7)
        XCTAssertEqual(input.getIntegerValueField(.mouseEventDeltaY), -9)
        XCTAssertEqual(input.flags, [.maskShift]); XCTAssertEqual(calls, 0); XCTAssertNil(c.position)
    }

    /// 失敗はイベントを改変せず、同じ設定の入力が続いてもwarpを再試行しない。
    @MainActor func testWarpFailurePassesNativeEventAndNeedsExplicitRetry() throws {
        var calls = 0
        let c = PointerMotionController(warp: { _ in calls += 1; return false }, displayRects: { [CGRect(x: 0, y: 0, width: 1000, height: 1000)] })
        let owner = PointerOwner(serviceID: 10, profileID: UUID(), gain: 0.5)
        _ = c.move(try event(at: CGPoint(x: 100, y: 100), dx: 0, dy: 0), owner: owner)
        let input = try event(at: CGPoint(x: 500, y: 500), dx: 4, dy: -4)
        XCTAssertEqual(c.move(input, owner: owner), .failed)
        XCTAssertEqual(input.location, CGPoint(x: 500, y: 500)); XCTAssertEqual(input.getIntegerValueField(.mouseEventDeltaX), 4)
        for _ in 0..<8 { XCTAssertEqual(c.move(input, owner: owner), .passthrough) }
        XCTAssertEqual(calls, 1); XCTAssertNil(c.position)
        c.reset(allowRetry: true)
        XCTAssertEqual(c.move(input, owner: owner), .anchored)
    }

    /// 計算中の世代破棄後に、古い位置やイベントを確定しない。
    @MainActor func testReentrantResetDoesNotCommitOldResult() throws {
        weak var reference: PointerMotionController?
        let c = PointerMotionController(warp: { _ in reference?.reset(); return true }, displayRects: { [CGRect(x: 0, y: 0, width: 1000, height: 1000)] })
        reference = c
        let owner = PointerOwner(serviceID: 10, profileID: UUID(), gain: 0.5)
        _ = c.move(try event(at: CGPoint(x: 100, y: 100), dx: 0, dy: 0), owner: owner)
        let input = try event(at: CGPoint(x: 500, y: 500), dx: 4, dy: 0)
        XCTAssertEqual(c.move(input, owner: owner), .passthrough)
        XCTAssertNil(c.position); XCTAssertEqual(input.location, CGPoint(x: 500, y: 500))
    }

    /// mouse down/up/drag/scrollの位置を、同じownerの表示位置へ揃える。
    @MainActor func testLocationAlignmentPreservesButtonsAndFlags() throws {
        let c = PointerMotionController(warp: { _ in true }, displayRects: { [CGRect(x: 0, y: 0, width: 1000, height: 1000)] })
        let owner = PointerOwner(serviceID: 10, profileID: UUID(), gain: 0.5)
        _ = c.move(try event(at: CGPoint(x: 100, y: 100), dx: 0, dy: 0), owner: owner)
        _ = c.move(try event(at: CGPoint(x: 900, y: 900), dx: 6, dy: 2), owner: owner)
        for type in [CGEventType.leftMouseDown, .leftMouseUp, .leftMouseDragged, .rightMouseDown, .otherMouseUp] {
            let input = try event(at: CGPoint(x: 800, y: 800), dx: 0, dy: 0, type: type)
            input.flags = [.maskCommand]
            c.align(input, owner: owner)
            XCTAssertEqual(input.location, CGPoint(x: 103, y: 101)); XCTAssertEqual(input.type, type)
            XCTAssertEqual(input.flags, [.maskCommand])
        }
        let scroll = try XCTUnwrap(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: 3, wheel2: 0, wheel3: 0))
        let nativeLineDelta = scroll.getIntegerValueField(.scrollWheelEventDeltaAxis1)
        c.align(scroll, owner: owner)
        XCTAssertEqual(scroll.location, CGPoint(x: 103, y: 101))
        XCTAssertEqual(scroll.getIntegerValueField(.scrollWheelEventDeltaAxis1), nativeLineDelta)
    }

    /// 端で外向き入力を溜めず、逆方向の最初の入力から戻れる。
    @MainActor func testBoundaryDoesNotAccumulateOutwardMotion() throws {
        let c = PointerMotionController(warp: { _ in true }, displayRects: { [CGRect(x: 0, y: 0, width: 100, height: 100)] })
        let owner = PointerOwner(serviceID: 10, profileID: UUID(), gain: 0.5)
        _ = c.move(try event(at: CGPoint(x: 98, y: 50), dx: 0, dy: 0), owner: owner)
        for _ in 0..<20 { _ = c.move(try event(at: CGPoint(x: 99, y: 50), dx: 40, dy: 0), owner: owner) }
        XCTAssertEqual(c.position, CGPoint(x: CGFloat(100).nextDown, y: 50))
        _ = c.move(try event(at: CGPoint(x: 98, y: 50), dx: -2, dy: 0), owner: owner)
        XCTAssertEqual(c.position, CGPoint(x: CGFloat(100).nextDown - 1, y: 50))
    }

    /// 画面配置の変更直後はクリックも旧画面座標を使わない。
    @MainActor func testDisplayLayoutChangeInvalidatesBeforeClick() throws {
        var frames = [CGRect(x: 0, y: 0, width: 1000, height: 1000)]
        let c = PointerMotionController(warp: { _ in true }, displayRects: { frames })
        let owner = PointerOwner(serviceID: 10, profileID: UUID(), gain: 0.5)
        _ = c.move(try event(at: CGPoint(x: 100, y: 100), dx: 0, dy: 0), owner: owner)
        frames = [CGRect(x: -500, y: 0, width: 500, height: 500)]
        let input = try event(at: CGPoint(x: -100, y: 100), dx: 0, dy: 0, type: .leftMouseDown)
        c.align(input, owner: owner)
        XCTAssertNil(c.position); XCTAssertEqual(input.location, CGPoint(x: -100, y: 100))
        XCTAssertEqual(c.move(try event(at: CGPoint(x: -100, y: 100), dx: 2, dy: 0), owner: owner), .anchored)
    }

    /// 小数位置でmaxへ達しても逆走させず、入力のない軸を動かさない。
    func testFractionalBoundaryPreservesDirectionAndUntouchedAxis() throws {
        let frame = CGRect(x: 0, y: 0, width: 100, height: 100)
        let atEdge = try XCTUnwrap(PointerRegion.clip(from: CGPoint(x: 99.75, y: 50), to: CGPoint(x: 100, y: 50), frames: [frame]))
        XCTAssertGreaterThanOrEqual(atEdge.x, 99.75)
        XCTAssertEqual(atEdge.x, CGFloat(100).nextDown)
        XCTAssertEqual(atEdge.y, 50)
        let horizontal = try XCTUnwrap(PointerRegion.clip(from: CGPoint(x: 98, y: 99.75), to: CGPoint(x: 102, y: 99.75), frames: [frame]))
        XCTAssertEqual(horizontal.x, CGFloat(100).nextDown)
        XCTAssertEqual(horizontal.y, 99.75)
        XCTAssertTrue(frame.contains(horizontal))
    }

    /// 補正座標が同じでも、別位置のnative cursorを同期更新する。
    @MainActor func testClippedOrZeroMovementStillUpdatesPhysicalCursor() throws {
        var warps: [CGPoint] = []
        let c = PointerMotionController(warp: { warps.append($0); return true }, displayRects: { [CGRect(x: 0, y: 0, width: 100, height: 100)] })
        let owner = PointerOwner(serviceID: 10, profileID: UUID(), gain: 0.5)
        _ = c.move(try event(at: CGPoint(x: 99, y: 50), dx: 0, dy: 0), owner: owner)
        _ = c.move(try event(at: CGPoint(x: 120, y: 50), dx: 0, dy: 0), owner: owner)
        XCTAssertEqual(warps, [CGPoint(x: 99, y: 50)])
        _ = c.move(try event(at: CGPoint(x: 120, y: 50), dx: 40, dy: 0), owner: owner)
        let boundary = try XCTUnwrap(c.position)
        _ = c.move(try event(at: CGPoint(x: 120, y: 50), dx: 40, dy: 0), owner: owner)
        XCTAssertEqual(warps.count, 3)
        XCTAssertEqual(warps.last, boundary)
    }

    /// 自動リセットや別ownerへの往復でも失敗を忘れず、明示設定変更で解除する。
    @MainActor func testFailureLatchSurvivesAutomaticResetAndOwnerRoundTrip() throws {
        var calls = 0
        let c = PointerMotionController(warp: { _ in calls += 1; return false }, displayRects: { [CGRect(x: 0, y: 0, width: 1000, height: 1000)] })
        let first = PointerOwner(serviceID: 10, profileID: UUID(), gain: 0.5)
        let second = PointerOwner(serviceID: 20, profileID: UUID(), gain: 0.5)
        for owner in [first, second] {
            _ = c.move(try event(at: CGPoint(x: 100, y: 100), dx: 0, dy: 0), owner: owner)
            XCTAssertEqual(c.move(try event(at: CGPoint(x: 500, y: 500), dx: 4, dy: 0), owner: owner), .failed)
            c.reset(allowRetry: false)
        }
        XCTAssertEqual(calls, 2)
        XCTAssertEqual(c.move(try event(at: CGPoint(x: 100, y: 100), dx: 0, dy: 0), owner: first), .passthrough)
        XCTAssertEqual(c.move(try event(at: CGPoint(x: 100, y: 100), dx: 0, dy: 0), owner: second), .passthrough)
        XCTAssertEqual(calls, 2)
        c.reset(allowRetry: true)
        XCTAssertEqual(c.move(try event(at: CGPoint(x: 100, y: 100), dx: 0, dy: 0), owner: first), .anchored)
    }

    /// 隣接する負原点の画面には進み、隙間がある別画面へは飛ばない。
    func testGeometrySupportsAdjacentNegativeOriginsAndRejectsGaps() {
        let adjacent = [CGRect(x: -100, y: 0, width: 100, height: 100), CGRect(x: 0, y: 0, width: 100, height: 100)]
        XCTAssertEqual(PointerRegion.clip(from: CGPoint(x: -1, y: 50), to: CGPoint(x: 2, y: 50), frames: adjacent), CGPoint(x: 2, y: 50))
        let gap = [CGRect(x: 0, y: 0, width: 100, height: 100), CGRect(x: 110, y: 0, width: 100, height: 100)]
        XCTAssertEqual(PointerRegion.clip(from: CGPoint(x: 99, y: 50), to: CGPoint(x: 120, y: 50), frames: gap), CGPoint(x: CGFloat(100).nextDown, y: 50))
        XCTAssertEqual(PointerRegion.clip(from: CGPoint(x: 99, y: 50), to: CGPoint(x: 1e12, y: 50), frames: gap), CGPoint(x: CGFloat(100).nextDown, y: 50))
        XCTAssertNil(PointerRegion.clip(from: .zero, to: CGPoint(x: CGFloat.infinity, y: 0), frames: adjacent))
        XCTAssertNil(PointerRegion.clip(from: .zero, to: CGPoint(x: 10, y: 0), frames: []))
    }

    /// 投稿せず、入力フィールドだけを持つ試験イベントを作る。
    private func event(at point: CGPoint, dx: Int64, dy: Int64, type: CGEventType = .mouseMoved) throws -> CGEvent {
        let value = try XCTUnwrap(CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left))
        value.setIntegerValueField(.mouseEventDeltaX, value: dx)
        value.setIntegerValueField(.mouseEventDeltaY, value: dy)
        return value
    }
}
