import CoreGraphics
import Foundation

struct PointerOwner: Hashable {
    let serviceID: UInt64
    let profileID: UUID
    let gain: Double
}

enum PointerMotionResult: Equatable { case passthrough, anchored, transformed, failed }

/// 実カーソル更新とイベントの座標補正を、独立した副作用境界へまとめる。
@MainActor final class PointerMotionController {
    private let warp: (CGPoint) -> Bool
    private let displayRects: () -> [CGRect]
    private(set) var position: CGPoint?
    private var currentOwner: PointerOwner?
    private var failedOwners: Set<PointerOwner> = []
    private var frames: [CGRect] = []
    private var remainderX: Double = 0
    private var remainderY: Double = 0
    private var generation: UInt64 = 0

    init(warp: @escaping (CGPoint) -> Bool, displayRects: @escaping () -> [CGRect]) {
        self.warp = warp
        self.displayRects = displayRects
    }

    /// owner変更や他機器の移動後に、古い座標へ引き戻さない。
    func reset(allowRetry: Bool = false) {
        generation &+= 1
        currentOwner = nil
        position = nil
        frames = []
        remainderX = 0
        remainderY = 0
        if allowRetry { failedOwners.removeAll() }
    }

    /// 押下・解放・スクロールの送り先を、直前に確定した実カーソル座標へ揃える。
    func align(_ event: CGEvent, owner: PointerOwner) {
        guard prepare(owner) else { return }
        refreshFrames()
        guard let position else { return }
        event.location = position
    }

    /// 絶対座標を再倍率化せず、元deltaを一度だけ積分して同期warpする。
    func move(_ event: CGEvent, owner: PointerOwner) -> PointerMotionResult {
        guard prepare(owner) else { return .passthrough }
        refreshFrames()
        let dx = event.getDoubleValueField(.mouseEventDeltaX)
        let dy = event.getDoubleValueField(.mouseEventDeltaY)
        guard dx.isFinite, dy.isFinite else { return fail(owner) }
        guard let previous = position else {
            let input = event.location
            guard PointerRegion.isFinite(input), frames.contains(where: { $0.contains(input) }) else { return fail(owner) }
            position = input
            return .anchored
        }
        let wanted = CGPoint(x: previous.x + CGFloat(dx * owner.gain), y: previous.y + CGFloat(dy * owner.gain))
        guard let target = PointerRegion.clip(from: previous, to: wanted, frames: frames) else { return fail(owner) }
        let token = generation
        // clipや小数丸めで同位置でも、native cursorが別位置なら必ず戻す。
        guard warp(target) else { return fail(owner) }
        // test用transportの再入や設定変更後に、旧世代の計算を確定しない。
        guard generation == token, currentOwner == owner else { return .passthrough }
        let outX = integerDelta(Double(target.x - previous.x) + remainderX)
        let outY = integerDelta(Double(target.y - previous.y) + remainderY)
        remainderX = target.x == wanted.x ? outX.remainder : 0
        remainderY = target.y == wanted.y ? outY.remainder : 0
        position = target
        event.location = target
        event.setIntegerValueField(.mouseEventDeltaX, value: outX.value)
        event.setIntegerValueField(.mouseEventDeltaY, value: outY.value)
        return .transformed
    }

    /// 倍率1と無効値は無補正。失敗した同じ設定を入力ごとに再試行しない。
    private func prepare(_ owner: PointerOwner) -> Bool {
        guard owner.gain.isFinite, (0.25...4).contains(owner.gain), owner.gain != 1 else {
            reset(allowRetry: false)
            return false
        }
        guard !failedOwners.contains(owner) else { return false }
        if currentOwner != owner {
            reset(allowRetry: false)
            currentOwner = owner
        }
        return true
    }

    /// 補正だけを停止し、元のイベントやボタン解放経路は変更しない。
    private func fail(_ owner: PointerOwner) -> PointerMotionResult {
        reset(allowRetry: false)
        failedOwners.insert(owner)
        return .failed
    }

    /// 配置が変わった最初のイベントから旧画面の座標を使わない。
    private func refreshFrames() {
        let updated = displayRects().filter(PointerRegion.isValid)
        if updated != frames {
            generation &+= 1
            position = nil
            remainderX = 0
            remainderY = 0
            frames = updated
        }
    }

    /// 小さい移動をイベント単位で捨てず、符号付きの分数を次へ繰り越す。
    private func integerDelta(_ value: Double) -> (value: Int64, remainder: Double) {
        if value >= Double(Int64.max) { return (Int64.max, 0) }
        if value <= Double(Int64.min) { return (Int64.min, 0) }
        let integer = Int64(value.rounded(.towardZero))
        return (integer, value - Double(integer))
    }
}

/// Quartzの画面領域だけを通る線分へ制限し、画面間の空白へ飛ばない。
enum PointerRegion {
    static func isFinite(_ point: CGPoint) -> Bool { point.x.isFinite && point.y.isFinite }
    static func isValid(_ rect: CGRect) -> Bool {
        rect.minX.isFinite && rect.minY.isFinite && rect.maxX.isFinite && rect.maxY.isFinite && rect.width > 0 && rect.height > 0
    }

    /// 画面構成を取得し、AppKit座標やRetina倍率を混ぜない。
    static func activeDisplays() -> [CGRect] {
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &count) == .success, count > 0 else { return [] }
        let capacity = count
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(capacity))
        let result = ids.withUnsafeMutableBufferPointer { CGGetActiveDisplayList(capacity, $0.baseAddress, &count) }
        guard result == .success else { return [] }
        return ids.prefix(Int(count)).map(CGDisplayBounds).filter(isValid)
    }

    /// 矩形との交差区間を連結し、始点から途切れず進める範囲だけを返す。
    static func clip(from start: CGPoint, to end: CGPoint, frames: [CGRect]) -> CGPoint? {
        guard isFinite(start), isFinite(end) else { return nil }
        let dx = Double(end.x - start.x), dy = Double(end.y - start.y)
        guard dx.isFinite, dy.isFinite else { return nil }
        let regions = frames.filter(isValid)
        guard regions.contains(where: { closedContains($0, start) }) else { return nil }
        var intervals: [(Double, Double)] = []
        for rect in regions {
            var low = 0.0, high = 1.0
            var intersects = true
            for (origin, delta, minimum, maximum) in [
                (Double(start.x), dx, Double(rect.minX), Double(rect.maxX)),
                (Double(start.y), dy, Double(rect.minY), Double(rect.maxY))
            ] {
                if delta == 0 {
                    if origin < minimum || origin > maximum { intersects = false; break }
                } else {
                    let a = (minimum - origin) / delta, b = (maximum - origin) / delta
                    low = max(low, min(a, b)); high = min(high, max(a, b))
                    if low > high { intersects = false; break }
                }
            }
            if intersects { intervals.append((low, high)) }
        }
        var reach = 0.0
        for interval in intervals.sorted(by: { $0.0 < $1.0 }) {
            // tの固定許容差は大deltaで実座標の隙間を接続するため加えない。
            if interval.0 > reach { break }
            reach = max(reach, interval.1)
        }
        let t = CGFloat(min(1, reach))
        let target = CGPoint(x: start.x + CGFloat(dx) * t, y: start.y + CGFloat(dy) * t)
        if regions.contains(where: { $0.contains(target) }) { return target }
        // 外周のmax境界は隣の画面がなければ内側へ置き、次の逆方向入力を溜めない。
        let candidates = regions.filter { closedContains($0, target) }.map { rect in
            CGPoint(x: target.x >= rect.maxX ? rect.maxX.nextDown : max(target.x, rect.minX),
                    y: target.y >= rect.maxY ? rect.maxY.nextDown : max(target.y, rect.minY))
        }
        return candidates.min { hypot($0.x - target.x, $0.y - target.y) < hypot($1.x - target.x, $1.y - target.y) }
    }

    private static func closedContains(_ rect: CGRect, _ point: CGPoint) -> Bool {
        point.x >= rect.minX && point.x <= rect.maxX && point.y >= rect.minY && point.y <= rect.maxY
    }
}
