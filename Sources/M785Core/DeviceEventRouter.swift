import Foundation

public enum RouteDecision: Sendable, Equatable { case handle; case passThrough(PassReason) }
public enum PassReason: Sendable, Equatable { case selfGenerated, senderUnavailable, senderZero, unknownSender, noTargetDevice }
public struct DeviceEventRouter: Sendable {
    public var targetServiceIDs: Set<UInt64>
    public init(targetServiceIDs: Set<UInt64> = []) { self.targetServiceIDs = targetServiceIDs }
    /// 現在接続中の対象機器と完全一致する入力だけを処理する。
    public func route(senderID: UInt64?, isSelfGenerated: Bool) -> RouteDecision {
        if isSelfGenerated { return .passThrough(.selfGenerated) }
        if targetServiceIDs.isEmpty { return .passThrough(.noTargetDevice) }
        guard let senderID else { return .passThrough(.senderUnavailable) }
        if senderID == 0 { return .passThrough(.senderZero) }
        return targetServiceIDs.contains(senderID) ? .handle : .passThrough(.unknownSender)
    }
}
