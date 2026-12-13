import M785Core

/// スリープ前に有効だった安全なセッションだけを、同じ世代で一度再開する。
struct WakeResumeGate {
    private var pendingGeneration: UInt64?

    /// stop後の世代へ予定を紐付け、安全停止・診断・停止中は予定を残さない。
    mutating func prepare(enabled: Bool, hadTap: Bool, state: EngineState, generation: UInt64) {
        let active = state == .running || state == .deviceAbsent
        pendingGeneration = enabled && hadTap && active ? generation : nil
    }

    /// wake通知を一度だけ消費し、その後の明示停止や設定変更を優先する。
    mutating func takeOnWake(enabled: Bool, generation: UInt64) -> UInt64? {
        defer { pendingGeneration = nil }
        guard enabled, pendingGeneration == generation else { return nil }
        return pendingGeneration
    }

    /// 本人停止・安全停止・変換オフで、未実行の予定を取消す。
    mutating func cancel() { pendingGeneration = nil }
}
