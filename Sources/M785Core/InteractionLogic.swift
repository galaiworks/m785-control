import Foundation

public struct HeldActionTable: Sendable {
    private struct Key: Hashable, Sendable { let service: UInt64; let button: PhysicalButton }
    private var storage: [Key: Action] = [:]
    public init() {}
    public var count: Int { storage.count }
    public func action(serviceID: UInt64, button: PhysicalButton) -> Action? { storage[Key(service: serviceID, button: button)] }
    /// 送信元を確認できない解放で、消費した押下の合成保持が残るかを調べる。
    public func requiresCleanupForUnmatchedRelease(button: PhysicalButton) -> Bool {
        storage.contains { $0.key.button == button && $0.value != .passthrough }
    }
    /// 押下時のアクションを固定し、途中の設定変更で解放先が変わることを防ぐ。
    @discardableResult public mutating func press(serviceID: UInt64, button: PhysicalButton, action: Action) -> Action {
        let key = Key(service: serviceID, button: button)
        if let existing = storage[key] { return existing }
        storage[key] = action
        return action
    }
    public mutating func release(serviceID: UInt64, button: PhysicalButton) -> Action? {
        storage.removeValue(forKey: Key(service: serviceID, button: button))
    }
    /// 停止時は保持を空にして、必要な合成解放を呼出側が実行できるよう返す。
    public mutating func releaseAll() -> [(UInt64, PhysicalButton, Action)] {
        defer { storage.removeAll() }
        return storage.map { ($0.key.service, $0.key.button, $0.value) }
    }
}
public struct GestureRecognizer: Sendable {
    public private(set) var dx: Double = 0
    public private(set) var dy: Double = 0
    public init() {}
    public mutating func move(x: Double, y: Double) { dx += x; dy += y }
    public mutating func reset() { dx = 0; dy = 0 }
    public func direction(threshold: Double) -> GestureDirection {
        guard max(abs(dx), abs(dy)) >= threshold else { return .tap }
        return abs(dx) >= abs(dy) ? (dx >= 0 ? .right : .left) : (dy >= 0 ? .down : .up)
    }
}
public enum ScrollTransformer {
    /// 倍率と縦横の反転を独立に適用する。機器の識別は呼出側で先に済ませる。
    public static func transform(x: Double, y: Double, settings: ScrollSettings) -> (x: Double, y: Double) {
        let speed = settings.speed.isFinite ? min(4, max(0.25, settings.speed)) : 1
        return (x * speed * (settings.invertHorizontal ? -1 : 1), y * speed * (settings.invertVertical ? -1 : 1))
    }
}
@MainActor public final class SequenceRunner {
    private var task: Task<Void, Never>?
    private var generation = 0
    public init() {}
    public var isRunning: Bool { task != nil }
    public func cancel() { generation += 1; task?.cancel(); task = nil }
    /// 中断可能な有限手順を実行し、前の実行が新しい実行状態を消さないよう世代で分離する。
    public func run(_ steps: [Step], sleeper: @escaping @Sendable (Int) async throws -> Void = { try await Task.sleep(for: .milliseconds($0)) }, execute: @escaping @MainActor (Action) -> Void) {
        cancel()
        let token = generation
        task = Task { @MainActor [weak self] in
            defer { if self?.generation == token { self?.task = nil } }
            for step in steps {
                await Task.yield()
                guard !Task.isCancelled else { return }
                do { if step.delayMs > 0 { try await sleeper(step.delayMs) } } catch { return }
                guard !Task.isCancelled else { return }
                execute(step.action)
            }
        }
    }
    public func waitUntilFinished() async { await task?.value }
}
