import AppKit
import Foundation
import M785Core

/// 通知処理が参照する、保持や変換を含まないセッションの生状態。
struct WakeSessionSnapshot {
    let enabled: Bool
    let hadTap: Bool
    let state: EngineState
}

/// 不変の購読集合。NotificationCenterの解除は任意スレッドから安全に行える。
private final class WakeNotificationSubscriptions: @unchecked Sendable {
    let center: NotificationCenter
    let tokens: [NSObjectProtocol]
    init(center: NotificationCenter, tokens: [NSObjectProtocol]) { self.center = center; self.tokens = tokens }
    deinit { for token in tokens { center.removeObserver(token) } }
}

/// 同じ通知経路を注入テストできる、main専用のsleep/wake協調子。
@MainActor
final class WakeResumeController {
    private let snapshot: @MainActor () -> WakeSessionSnapshot
    private let stopSession: @MainActor () -> Void
    private let startSession: @MainActor () -> Void
    private var generation: UInt64 = 0
    private var gate = WakeResumeGate()
    private var pendingTask: Task<Void, Never>?
    private var subscriptions: WakeNotificationSubscriptions?

    init(notificationCenter: NotificationCenter,
         snapshot: @escaping @MainActor () -> WakeSessionSnapshot,
         stop: @escaping @MainActor () -> Void,
         start: @escaping @MainActor () -> Void) {
        self.snapshot = snapshot
        self.stopSession = stop
        self.startSession = start
        let sleep = notificationCenter.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.willSleep() }
        }
        let wake = notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.didWake() }
        }
        subscriptions = WakeNotificationSubscriptions(center: notificationCenter, tokens: [sleep, wake])
    }

    /// 明示停止と変換オフは、通知と予約済みTaskの両方を取消す。
    func cancel() {
        generation &+= 1
        gate.cancel()
        pendingTask?.cancel()
        pendingTask = nil
    }

    /// 入力の保持を先に解放し、その停止後の世代へ再開予定を紐付ける。
    private func willSleep() {
        let previous = snapshot()
        stopSession()
        gate.prepare(enabled: previous.enabled, hadTap: previous.hadTap, state: previous.state, generation: generation)
    }

    /// 予約と実行の間に本人が停止した場合は、遅れて届く起動を破棄する。
    private func didWake() {
        guard let token = gate.takeOnWake(enabled: snapshot().enabled, generation: generation) else { return }
        pendingTask = Task { @MainActor [weak self] in
            guard let self, !Task.isCancelled, self.generation == token, self.snapshot().enabled else { return }
            // start()内の通常stopで自分自身をcancelしないよう、実行前に予約を外す。
            self.pendingTask = nil
            // 世代確認から再開までは同じmain actorの一処理で完了させる。
            self.startSession()
        }
    }
}
