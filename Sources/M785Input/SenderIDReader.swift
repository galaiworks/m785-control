import CoreGraphics

enum SenderIDReader {
    /// 非文書化の送信元欄への依存をここへ隔離する。取得不能時は推測しない。
    static func read(_ event: CGEvent) -> UInt64? {
        guard let field = CGEventField(rawValue: 87) else { return nil }
        let value = event.getIntegerValueField(field)
        guard value >= 0 else { return nil }
        return UInt64(value)
    }
}
