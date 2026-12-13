import CoreGraphics

/// 投稿した件数と生成失敗を区別する。OSでの受信成功は表さない。
struct KeySendResult: Equatable {
    var posted = 0
    var failed = 0
}

/// 自分で合成するキーの修飾遷移と、解放できていない所有を管理する。
@MainActor
final class KeyEventTransport {
    private struct Binding {
        let flags: UInt64
        let modifiers: [UInt16]
        var cleanupAttempted = false
    }
    private static let modifiers: [(UInt16, UInt64)] = [(59, 1 << 18), (58, 1 << 19), (56, 1 << 17), (55, 1 << 20)]
    private let make: (UInt16, UInt64, Bool) -> CGEvent?
    private let post: (CGEvent) -> Void
    private var active: [UInt16: Binding] = [:]
    private var owners: [UInt16: Int] = [:]
    private var modifierDeviceBits: [UInt16: UInt64] = [:]

    init(make: ((UInt16, UInt64, Bool) -> CGEvent?)? = nil,
         post: @escaping (CGEvent) -> Void = { SyntheticEvent.post($0) }) {
        let source = CGEventSource(stateID: .privateState)
        self.make = make ?? { code, _, down in
            guard let source else { return nil }
            return CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down)
        }
        self.post = post
    }

    var outstandingActionCount: Int { active.count }
    var unreleasedKeyCodes: [UInt16] { Set(Array(active.keys) + Array(owners.keys)).sorted() }

    /// Downは必要な全イベントを先に生成し、失敗時は一切投稿しない。
    func send(code: UInt16, flags: UInt64, down: Bool) -> KeySendResult {
        if !down { return release(code: code, cleanup: false) }
        guard active[code] == nil else { return .init(failed: 1) }
        var modifiers = Self.modifiers.filter { flags & $0.1 != 0 }.map(\.0)
        let primaryIsModifier = Self.modifiers.contains { $0.0 == code }
        if primaryIsModifier, !modifiers.contains(code) { modifiers.append(code) }
        modifiers.sort { rank($0) < rank($1) }
        var next = owners
        var nextDeviceBits = modifierDeviceBits
        var events: [CGEvent] = []
        for modifier in modifiers {
            let previous = next[modifier, default: 0]
            next[modifier] = previous + 1
            if previous == 0 {
                guard let event = prepare(code: modifier, flags: modifierFlags(next), down: true, modifier: true) else {
                    return .init(failed: 1)
                }
                let existingBits = nextDeviceBits.values.reduce(0, |)
                nextDeviceBits[modifier] = (event.flags.rawValue & 0xffff) & ~existingBits
                event.flags = CGEventFlags(rawValue: event.flags.rawValue | nextDeviceBits.values.reduce(0, |))
                events.append(event)
            }
        }
        if !primaryIsModifier {
            guard let event = prepare(code: code, flags: flags, down: true, modifier: false) else { return .init(failed: 1) }
            events.append(event)
        }
        owners = next
        modifierDeviceBits = nextDeviceBits
        active[code] = .init(flags: flags, modifiers: modifiers)
        return emit(events)
    }

    /// 明示的な中断で1度だけ解放を試み、失敗した所有は残して報告する。
    func releaseAll() -> KeySendResult {
        var result = KeySendResult()
        for code in active.keys.sorted() {
            let step = release(code: code, cleanup: true)
            result.posted += step.posted
            result.failed += step.failed
        }
        return result
    }

    /// 主キーを解放してから、最後の所有者を失う修飾キーを逆順で解放する。
    private func release(code: UInt16, cleanup: Bool) -> KeySendResult {
        guard var binding = active[code] else { return .init() }
        if binding.cleanupAttempted { return .init(failed: 1) }
        if cleanup { binding.cleanupAttempted = true; active[code] = binding }
        var next = owners
        var nextDeviceBits = modifierDeviceBits
        var events: [CGEvent] = []
        if !Self.modifiers.contains(where: { $0.0 == code }) {
            guard let event = prepare(code: code, flags: binding.flags, down: false, modifier: false) else { return .init(failed: 1) }
            events.append(event)
        }
        for modifier in binding.modifiers.reversed() {
            let previous = next[modifier, default: 0]
            if previous <= 1 { next.removeValue(forKey: modifier) }
            else { next[modifier] = previous - 1 }
            if previous == 1 {
                let removedBits = nextDeviceBits.removeValue(forKey: modifier) ?? 0
                guard let event = prepare(code: modifier, flags: modifierFlags(next), down: false, modifier: true) else {
                    return .init(failed: 1)
                }
                event.flags = CGEventFlags(rawValue: (event.flags.rawValue & ~removedBits) | nextDeviceBits.values.reduce(0, |))
                events.append(event)
            }
        }
        owners = next
        modifierDeviceBits = nextDeviceBits
        active.removeValue(forKey: code)
        return emit(events)
    }

    /// 自然生成された矢印識別だけを維持し、未知のflagsを持ち越さない。
    private func prepare(code: UInt16, flags: UInt64, down: Bool, modifier: Bool) -> CGEvent? {
        guard let event = make(code, flags, down) else { return nil }
        let intrinsic = event.flags.rawValue
        if modifier {
            event.type = .flagsChanged
            event.flags = CGEventFlags(rawValue: flags | (intrinsic & 0xffff & ~0x100))
        } else {
            event.type = down ? .keyDown : .keyUp
            let identity = (123...126).contains(code) ? intrinsic & 0x00a00000 : 0
            event.flags = CGEventFlags(rawValue: flags | identity)
        }
        event.setIntegerValueField(.eventSourceUserData, value: SyntheticEvent.marker)
        return event
    }

    /// 自分の所有だけから累積修飾を計算する。
    private func modifierFlags(_ values: [UInt16: Int]) -> UInt64 {
        Self.modifiers.reduce(0) { $0 | (values[$1.0, default: 0] > 0 ? $1.1 : 0) }
    }
    private func rank(_ code: UInt16) -> Int { Self.modifiers.firstIndex { $0.0 == code } ?? 4 }

    /// 投稿APIに受信成否の戻り値はないため、呼出し件数だけを返す。
    private func emit(_ events: [CGEvent]) -> KeySendResult {
        for event in events { post(event) }
        return .init(posted: events.count)
    }
}
