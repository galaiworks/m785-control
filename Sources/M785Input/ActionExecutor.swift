import AppKit
import CoreGraphics
import M785Core

enum SyntheticEvent {
    static let marker: Int64 = 0x4d373835434f4e54
    /// 自作イベントに印を付け、入力変換の再入を防ぐ。
    static func post(_ event: CGEvent?) {
        guard let event else { return }
        event.setIntegerValueField(.eventSourceUserData, value: marker)
        event.post(tap: .cghidEventTap)
    }
}

@MainActor final class ActionExecutor {
    private struct Chord: Hashable { let code: UInt16; let flags: UInt64 }
    private var keys: [Chord: Int] = [:]
    private var emittedKeyFlags: [UInt16: UInt64] = [:]
    private var mice: [Int: Int] = [:]
    private let keySink: (@MainActor (UInt16, UInt64, Bool) -> Void)?
    private let transport: KeyEventTransport
    private(set) var transmissionCounts = KeySendResult()
    private let appLauncher: (@MainActor (String?) -> Void)?
    private var launchEpoch: UInt64 = 0
    let sequence = SequenceRunner()
    var onMessage: ((InputDiagnosticMessage) -> Void)?
    init(keySink: (@MainActor (UInt16, UInt64, Bool) -> Void)? = nil,
         appLauncher: (@MainActor (String?) -> Void)? = nil,
         transport: KeyEventTransport? = nil) {
        self.appLauncher = appLauncher
        self.keySink = keySink
        self.transport = transport ?? KeyEventTransport()
    }

    var outstandingActionCount: Int { keySink == nil ? transport.outstandingActionCount : emittedKeyFlags.count }
    var unreleasedKeyCodes: [UInt16] { keySink == nil ? transport.unreleasedKeyCodes : emittedKeyFlags.keys.sorted() }

    /// 同じ合成キーを複数ボタンが保持しても、最後の解放まで維持する。
    func key(_ code: UInt16, flags: UInt64, down: Bool) {
        // macOSは矢印をnumericPadビットでも識別するため、通常キーと区別して付加する。
        let flags = (123...126).contains(code) ? flags | CGEventFlags.maskNumericPad.rawValue : flags
        let chord = Chord(code: code, flags: flags)
        let count = keys[chord, default: 0]
        let sameCodeCount = keys.reduce(0) { $0 + ($1.key.code == code ? $1.value : 0) }
        if down {
            keys[chord] = count + 1
            if sameCodeCount > 0 { return }
            emittedKeyFlags[code] = flags
        } else {
            guard count > 0 else { return }
            if count > 1 { keys[chord] = count - 1; return }
            keys.removeValue(forKey: chord)
            if sameCodeCount > 1 { return }
        }
        // 同一キーの重複保持では最初の修飾を維持し、最後の所有者で一度だけ解放する。
        let emittedFlags = emittedKeyFlags[code] ?? flags
        let result: KeySendResult
        if let keySink { keySink(code, emittedFlags, down); result = .init(posted: 1) }
        else { result = transport.send(code: code, flags: emittedFlags, down: down) }
        transmissionCounts.posted += result.posted
        transmissionCounts.failed += result.failed
        if result.failed > 0 {
            if down { keys.removeValue(forKey: chord); emittedKeyFlags.removeValue(forKey: code) }
            else { keys[chord] = count }
            onMessage?(.keyPostFailed(code: code, flags: emittedFlags, down: down))
            return
        }
        // 送信要求とOSへの到達は区別する。自分が割り当てた操作だけを上限付き診断へ渡す。
        onMessage?(.key(code: code, flags: emittedFlags, down: down))
        if !down { emittedKeyFlags.removeValue(forKey: code) }
    }
    func mouse(_ button: Int, down: Bool, at point: CGPoint) {
        guard (0...7).contains(button), let cgButton = CGMouseButton(rawValue: UInt32(button)) else { return }
        let count = mice[button, default: 0]
        if down { mice[button] = count + 1; if count > 0 { return } }
        else {
            guard count > 0 else { return }
            if count > 1 { mice[button] = count - 1; return }
            mice.removeValue(forKey: button)
        }
        let type: CGEventType = button == 0 ? (down ? .leftMouseDown : .leftMouseUp) : button == 1 ? (down ? .rightMouseDown : .rightMouseUp) : (down ? .otherMouseDown : .otherMouseUp)
        SyntheticEvent.post(CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: cgButton))
    }
    /// 単発アクションでは押下と解放を同じ処理内で対にする。
    func pulse(_ action: Action, at point: CGPoint) {
        switch action {
        case let .keyCombo(code, flags): key(code, flags: flags, down: true); key(code, flags: flags, down: false)
        case let .mouseButton(button): mouse(button, down: true, at: point); mouse(button, down: false, at: point)
        case let .systemAction(value): system(value)
        case let .launchApp(path): requestLaunch(path)
        case let .sequence(steps):
            let flattened = flatten(steps)
            sequence.run(flattened) { [weak self] action in self?.pulse(action, at: point) }
        default: break
        }
    }
    /// ファイル検査とアプリ起動はtapから戻った後に行い、停止済みの要求は破棄する。
    private func requestLaunch(_ path: String?) {
        let epoch = launchEpoch
        Task { @MainActor [weak self] in
            guard let self, self.launchEpoch == epoch else { return }
            if let appLauncher = self.appLauncher { appLauncher(path); return }
            let selectedPath: String
            if let path {
                guard path.hasPrefix("/"), path.lowercased().hasSuffix(".app"), FileManager.default.fileExists(atPath: path) else {
                    self.onMessage?(.message("起動するアプリが見つかりません。")); return
                }
                selectedPath = path
            } else {
                let names = ["/System/Applications/Apps.app", "/System/Applications/Launchpad.app"]
                guard let found = names.first(where: { FileManager.default.fileExists(atPath: $0) }) else {
                    self.onMessage?(.message("このmacOSではアプリ一覧の起動方法を確認できません。")); return
                }
                selectedPath = found
            }
            NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: selectedPath), configuration: .init())
        }
    }
    private func flatten(_ steps: [Step], depth: Int = 1) -> [Step] {
        guard depth <= 4 else { return [] }
        var result: [Step] = []
        for step in steps {
            if case let .sequence(children) = step.action {
                var nested = flatten(children, depth: depth + 1)
                if !nested.isEmpty { nested[0].delayMs += step.delayMs }
                result.append(contentsOf: nested)
            } else { result.append(step) }
        }
        return result
    }
    private func system(_ action: SystemAction) {
        let cmd: UInt64 = 1 << 20, ctrl: UInt64 = 1 << 18
        switch action {
        case .back: pulse(.keyCombo(keyCode: 33, modifiers: cmd), at: .zero)
        case .forward: pulse(.keyCombo(keyCode: 30, modifiers: cmd), at: .zero)
        case .spaceLeft: pulse(.keyCombo(keyCode: 123, modifiers: ctrl), at: .zero)
        case .spaceRight: pulse(.keyCombo(keyCode: 124, modifiers: ctrl), at: .zero)
        case .missionControl: pulse(.keyCombo(keyCode: 126, modifiers: ctrl), at: .zero)
        case .appExpose: pulse(.keyCombo(keyCode: 125, modifiers: ctrl), at: .zero)
        case .showDesktop: pulse(.keyCombo(keyCode: 103, modifiers: 0), at: .zero)
        case .screenshot: pulse(.keyCombo(keyCode: 21, modifiers: cmd | (1 << 17)), at: .zero)
        case .launchpad: requestLaunch(nil)
        case .volumeUp: media(0)
        case .volumeDown: media(1)
        case .mute: media(7)
        case .playPause: media(16)
        }
    }
    private func media(_ code: Int) {
        for down in [true, false] {
            let flag = down ? 0xa : 0xb
            let event = NSEvent.otherEvent(with: .systemDefined, location: .zero, modifierFlags: [], timestamp: 0,
                                          windowNumber: 0, context: nil, subtype: 8,
                                          data1: (code << 16) | (flag << 8), data2: -1)
            SyntheticEvent.post(event?.cgEvent)
        }
    }
    /// 中断時は自分が保持したキーとボタンだけを解放する。
    func releaseAll() {
        launchEpoch &+= 1
        sequence.cancel()
        let point = CGEvent(source: nil)?.location ?? .zero
        let oldKeys = keys; let oldMice = mice
        if keySink != nil {
            for chord in oldKeys.keys { keys[chord] = 1; key(chord.code, flags: chord.flags, down: false) }
        } else {
            let result = transport.releaseAll()
            transmissionCounts.posted += result.posted
            transmissionCounts.failed += result.failed
            let remaining = Set(transport.unreleasedKeyCodes)
            for code in Array(emittedKeyFlags.keys) where !remaining.contains(code) {
                let flags = emittedKeyFlags.removeValue(forKey: code) ?? 0
                onMessage?(.key(code: code, flags: flags, down: false))
            }
            keys = keys.filter { remaining.contains($0.key.code) }
            for code in remaining where emittedKeyFlags[code] != nil {
                onMessage?(.keyPostFailed(code: code, flags: emittedKeyFlags[code] ?? 0, down: false))
            }
        }
        for button in oldMice.keys { mice[button] = 1; mouse(button, down: false, at: point) }
    }
}
