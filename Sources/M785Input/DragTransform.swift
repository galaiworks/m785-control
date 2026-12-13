import CoreGraphics
import M785Core

enum DragTransform {
    /// 合成した押下と同じボタンへドラッグを変換し、消費した押下の元ドラッグは漏らさない。
    static func apply(_ event: CGEvent, action: Action) {
        switch action {
        case .passthrough: break
        case let .mouseButton(button):
            event.type = button == 0 ? .leftMouseDragged : button == 1 ? .rightMouseDragged : .otherMouseDragged
            event.setIntegerValueField(.mouseEventButtonNumber, value: Int64(button))
        case .gesture: break
        default:
            event.type = .mouseMoved
            event.setIntegerValueField(.mouseEventButtonNumber, value: 0)
        }
    }
}
