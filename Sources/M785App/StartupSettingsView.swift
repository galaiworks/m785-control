import AppKit
import M785Core
import SwiftUI

/// 自動起動・常駐に関する設定を表示するカードビュー。
internal struct StartupSettingsView: View {
    @ObservedObject var model: AppModel

    /// ログイン時起動トグルの切り替えをモデルへ伝えるバインディング。
    private var launchAtLoginBinding: Binding<Bool> {
        Binding(
            get: { model.loginItemStatus == .enabled },
            set: { value in
                Task {
                    await model.setLaunchAtLogin(value)
                }
            }
        )
    }

    /// 起動時に前回の有効状態を復元するトグルのバインディング。
    private var restoreEnabledOnLaunchBinding: Binding<Bool> {
        Binding(
            get: { model.restoreEnabledOnLaunch },
            set: { value in
                model.setRestoreEnabledOnLaunch(value)
            }
        )
    }

    /// ログイン時起動トグルを操作不可にする条件。
    private var isLaunchAtLoginDisabled: Bool {
        model.isUpdatingLoginItem
    }

    /// OS から取得したログイン項目の状態に対応する表示文言を返す。
    private var loginItemStatusText: String {
        switch model.loginItemStatus {
        case .notRegistered:
            return L10n.text("未登録")
        case .enabled:
            return L10n.text("登録済み")
        case .requiresApproval:
            return L10n.text("システム設定で承認が必要です")
        case .notFound:
            return L10n.text("登録先を確認できません。オンにすると登録を試みます。")
        }
    }

    /// OS のログイン項目状態に応じたインジケータ色を返す。
    private var loginItemStatusColor: Color {
        switch model.loginItemStatus {
        case .notRegistered:
            return .secondary
        case .enabled:
            return .green
        case .requiresApproval:
            return .orange
        case .notFound:
            return .red
        }
    }

    /// OS のログイン項目状態に応じた本文テキスト色を返す。
    private var loginItemStatusTextColor: Color {
        switch model.loginItemStatus {
        case .requiresApproval, .notFound:
            return loginItemStatusColor
        case .notRegistered, .enabled:
            return .primary
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L10n.text("自動起動・常駐"))
                .font(.headline)

            VStack(alignment: .leading, spacing: 10) {
                StartupToggleRow(
                    title: L10n.text("ログイン時に起動"),
                    helpText: L10n.text("Macへのログイン時にM785 Controlを起動します。macOSで承認が必要な場合は、ログイン項目の設定で許可してください。権限は自動承認されません。"),
                    isOn: launchAtLoginBinding,
                    isDisabled: isLaunchAtLoginDisabled
                )

                StartupToggleRow(
                    title: L10n.text("起動時に前回の有効状態を復元"),
                    helpText: L10n.text("前回有効だった割り当てだけを起動時に再開します。明示的に停止した場合、入力確認中、権限がない場合、設定が壊れている場合は自動で有効にしません。"),
                    isOn: restoreEnabledOnLaunchBinding,
                    isDisabled: false
                )
            }

            Divider()

            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .center, spacing: 6) {
                    Circle()
                        .fill(loginItemStatusColor)
                        .frame(width: 8, height: 8)
                        .accessibilityHidden(true)

                    Text(L10n.text("ログイン項目の状態"))
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    if model.isUpdatingLoginItem {
                        ProgressView()
                            .controlSize(.small)
                    }
                }

                Text(loginItemStatusText)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(loginItemStatusTextColor)
                    .fixedSize(horizontal: false, vertical: true)

                Button(L10n.text("ログイン項目の設定を開く")) {
                    model.openLoginItemSettings()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(L10n.text("ウィンドウを閉じてもメニューバーに常駐します。"))
                    .fixedSize(horizontal: false, vertical: true)
                Text(L10n.text("スリープ前に有効だった割り当ては復帰後に再開します。"))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .m785Card(padding: 16)
        .onAppear {
            model.refreshLoginItemStatus()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.refreshLoginItemStatus()
        }
    }
}

/// トグル項目と横並びのヘルプボタンをまとめる行ビュー。
private struct StartupToggleRow: View {
    let title: String
    let helpText: String
    @Binding var isOn: Bool
    let isDisabled: Bool

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            HStack(alignment: .center, spacing: 4) {
                Text(title)
                    .font(.body)
                    .foregroundStyle(isDisabled ? Color.secondary : Color.primary)
                    .fixedSize(horizontal: false, vertical: true)

                StartupHelpButton(helpText: helpText)
            }

            Spacer(minLength: 12)

            Toggle(title, isOn: $isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .disabled(isDisabled)
        }
    }
}

/// ホバーツールチップとクリック時のポップオーバーで説明を表示する小さなヘルプボタン。
private struct StartupHelpButton: View {
    let helpText: String
    @State private var isPopoverPresented = false

    var body: some View {
        Button {
            isPopoverPresented.toggle()
        } label: {
            Image(systemName: "questionmark.circle")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L10n.text("説明を表示"))
        .help(helpText)
        .popover(isPresented: $isPopoverPresented, arrowEdge: .bottom) {
            ScrollView(.vertical) {
                Text(helpText)
                    .font(.callout)
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
            }
            .frame(width: 280)
            .frame(minHeight: 72, idealHeight: 112, maxHeight: 180)
            .padding(12)
            .onExitCommand {
                isPopoverPresented = false
            }
        }
    }
}
