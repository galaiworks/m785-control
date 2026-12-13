import Foundation
import ServiceManagement

/// OSが返すログイン項目の状態を、UIとテストから共通して扱う。
enum LoginItemStatus: Sendable, Equatable {
    case notRegistered, enabled, requiresApproval, notFound
}

/// ログイン項目の副作用を、実OSと単体テストで分離する内部境界。
@MainActor
protocol LoginItemServicing {
    var status: LoginItemStatus { get }
    func setEnabled(_ enabled: Bool) async throws
    func openSettings()
}

/// macOS標準のログイン項目を操作し、表示状態を独自の設定で捏造しない。
@MainActor
final class SystemLoginItemService: LoginItemServicing {
    var status: LoginItemStatus {
        switch SMAppService.mainApp.status {
        case .notRegistered: .notRegistered
        case .enabled: .enabled
        case .requiresApproval: .requiresApproval
        case .notFound: .notFound
        @unknown default: .notFound
        }
    }

    /// 明示された登録・解除だけを行い、OS側で拒否された設定を上書きしない。
    func setEnabled(_ enabled: Bool) async throws {
        let currentStatus = status
        if enabled {
            if currentStatus == .enabled { return }
            if currentStatus == .requiresApproval { openSettings(); return }
            try SMAppService.mainApp.register()
        } else if currentStatus == .enabled || currentStatus == .requiresApproval {
            try await SMAppService.mainApp.unregister()
        }
    }

    /// 本人の承認や設定変更が必要なmacOS標準画面を開く。
    func openSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }
}

/// 起動時の復元希望だけを、マウス設定やOSの登録状態から分けて保存する。
struct StartupPreference {
    static let restoreKey = "M785Control.restoreEnabledOnLaunch"
    private let defaults: UserDefaults
    init(defaults: UserDefaults = .standard) { self.defaults = defaults }
    func load() -> Bool { defaults.bool(forKey: Self.restoreKey) }
    func save(_ value: Bool) { defaults.set(value, forKey: Self.restoreKey) }
}
