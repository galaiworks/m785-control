import CoreGraphics
import M785Core

struct KeyboardButtonInput {
    let button: PhysicalButton
    let pressed: Bool
    let nativeAction: Action

    /// 実測したM785DRのキー形式サイド入力だけを、対象照合後に正規化する。
    static func decode(_ type: CGEventType, event: CGEvent, decision: RouteDecision) -> KeyboardButtonInput? {
        guard decision == .handle,
              event.getIntegerValueField(.eventSourceUserData) != SyntheticEvent.marker,
              type == .keyDown || type == .keyUp else { return nil }
        let code = event.getIntegerValueField(.keyboardEventKeycode)
        let button: PhysicalButton
        switch code {
        case 123: button = .b4
        case 124: button = .b5
        default: return nil
        }
        let modifierMask: UInt64 = (1 << 17) | (1 << 18) | (1 << 19) | (1 << 20) | (1 << 23)
        return .init(button: button, pressed: type == .keyDown,
                     nativeAction: .keyCombo(keyCode: UInt16(code), modifiers: event.flags.rawValue & modifierMask))
    }
}

struct KeyboardButtonHolds {
    private struct Binding {
        let serviceID: UInt64
        let action: Action
        let native: Action
    }
    private var bindings: [String: Binding] = [:]
    private var order: [String] = []
    var isEmpty: Bool { bindings.isEmpty }
    /// 元のキー操作と割り当てを、押下時の内容で保持する。
    mutating func remember(key: String, serviceID: UInt64, action: Action, native: Action) {
        guard action != .passthrough, bindings[key] == nil else { return }
        bindings[key] = .init(serviceID: serviceID, action: action, native: native)
        order.append(key)
    }
    /// 解放時に押下元の通常操作を取り出す。
    mutating func release(key: String) -> Action? {
        order.removeAll { $0 == key }
        return bindings.removeValue(forKey: key)?.native
    }
    /// 同じ対象機器のキー由来マウス保持に対応するドラッグを返す。
    func mouseDragAction(serviceID: UInt64) -> Action? {
        for key in order.reversed() {
            guard let binding = bindings[key], binding.serviceID == serviceID else { continue }
            if case .mouseButton = binding.action { return binding.action }
        }
        return nil
    }
    /// 機器を特定できない解放では、キーコードを読まず安全側で保持を解除する。
    func shouldStopOnUnmatchedKeyUp(isSelfGenerated: Bool, senderIsKnownOtherDevice: Bool = false) -> Bool {
        !isSelfGenerated && !senderIsKnownOtherDevice && !isEmpty
    }
    /// 停止や機器切断時に元操作を含む保持情報を破棄する。
    mutating func clear() { bindings.removeAll(); order.removeAll() }
}
