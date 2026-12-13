import AppKit
import M785Core
import SwiftUI

/// エンジン診断情報・入力確認・イベントログを表示する画面（hidCallbacks は非使用のため非表示）。
struct DiagnosticsView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                headerControls
                metricsGrid
                lastPressedCard
                recentEventsCard

                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(L10n.text("操作の動作テスト"))
                                .font(.headline)
                            Text(L10n.text("マウスの割り当てを有効にしたまま確認できます。"))
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button(L10n.text("操作の動作テストを開く")) {
                            model.presentActionVerificationWindow()
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(!model.settings.enabled)
                    }
                
                    if let controller = model.actionVerificationController {
                        ActionVerificationStatusView(controller: controller)
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(.quaternary.opacity(0.35))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(.separator.opacity(0.6), lineWidth: 1)
                )
                honestyNoticeCard
            }
            .padding(20)
        }
    }

    // 診断画面のヘッダーと、入力確認・変換の停止/開始操作を表示する
    private var headerControls: some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(L10n.text("診断・入力確認"))
                    .font(.title3.weight(.bold))
                Text(L10n.text("約0.5秒ごとに状態を更新します。入力確認は識別のみ（変換オフ）、割り当てのテストは右上の「変換」を有効にして行います。"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            if model.isEngineRunning {
                Button(model.settings.enabled ? L10n.text("変換を停止") : L10n.text("入力確認を停止")) {
                    model.stopInputCheck()
                }
                .help(
                    model.settings.enabled
                        ? L10n.text("現在の変換（割り当ての実行）を停止します。")
                        : L10n.text("ボタン番号を調べる入力確認を停止します。")
                )
            } else {
                Button(L10n.text("入力確認（変換オフ）")) {
                    Task {
                        await model.startInputCheck()
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(M785Theme.tealAccent)
                .help(L10n.text("入力確認はボタンの番号を調べるための機能で、割り当てを実行しません。割り当てを試すには右上の「変換」を有効にしてください。"))
            }
        }
    }

    private var metricsGrid: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 165), spacing: 12)], spacing: 12) {
            DiagnosticMetricCard(
                title: L10n.text("接続状態"),
                value: model.diagnostics.deviceConnected ? L10n.text("接続中") : L10n.text("未接続"),
                detail: "M785DR (0x32C2 / 0x0012)",
                accent: model.diagnostics.deviceConnected ? M785Theme.tealAccent : M785Theme.warningAmber
            )
            DiagnosticMetricCard(
                title: L10n.text("エンジン状態"),
                value: model.isEngineRunning ? (model.settings.enabled ? L10n.text("割り当て動作中") : L10n.text("識別のみ（変換オフ）")) : model.diagnostics.state.title,
                detail: model.settings.enabled ? L10n.text("変換: 有効") : L10n.text("変換: オフ"),
                accent: model.isEngineRunning ? M785Theme.tealAccent : .secondary
            )
            DiagnosticMetricCard(
                title: L10n.text("権限状態"),
                value: permissionSummary,
                detail: missingPermissionsDetail,
                accent: (model.isAccessibilityTrusted && model.isInputMonitoringGranted) ? M785Theme.tealAccent : M785Theme.warningAmber
            )
            DiagnosticMetricCard(
                title: L10n.text("対象一致数"),
                value: "\(model.diagnostics.matched)",
                detail: L10n.text("M785DR と一致した入力"),
                accent: M785Theme.tealAccent
            )
            DiagnosticMetricCard(
                title: L10n.text("透過数"),
                value: "\(model.diagnostics.passedThrough)",
                detail: L10n.text("そのまま通過した入力"),
                accent: .secondary
            )
            DiagnosticMetricCard(
                title: L10n.text("保持中アクション"),
                value: "\(model.diagnostics.heldActions)",
                detail: L10n.text("押下・待機中の処理数"),
                accent: model.diagnostics.heldActions > 0 ? M785Theme.warningAmber : .secondary
            )
        }
    }

    private var lastPressedCard: some View {
        HStack(spacing: 12) {
            Image(systemName: "hand.point.up.left.fill")
                .font(.title3)
                .foregroundStyle(model.recentPressedButton != nil ? M785Theme.warningAmber : M785Theme.tealAccent)

            VStack(alignment: .leading, spacing: 3) {
                Text(L10n.text("いま押したボタン（対象機器の押下のみ記録）"))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                if let button = model.diagnostics.lastButton {
                    HStack(spacing: 8) {
                        Text(L10n.text("\(button.title)（ボタン \(button.rawValue)）"))
                            .font(.headline)
                        if let time = model.diagnostics.lastButtonTime {
                            Text(time, format: .dateTime.hour().minute().second())
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                } else {
                    Text(L10n.text("まだ対象機器からのボタン押下は検出されていません。"))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            if let button = model.diagnostics.lastButton {
                Button(L10n.text("このボタンを割り当て画面で開く")) {
                    model.jumpToButton(button)
                }
                .controlSize(.small)
            }
        }
        .m785Card(padding: 14)
    }

    private var recentEventsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(L10n.text("最近の診断イベント（\(model.diagnostics.recent.count) 件）"))
                    .font(.headline)
                Spacer()
                Button(L10n.text("今すぐ更新")) {
                    model.refreshDiagnostics()
                    model.refreshPermissions()
                }
                .controlSize(.small)
            }

            if model.diagnostics.recent.isEmpty {
                Text(L10n.text("イベントログはまだありません。「入力確認（変換オフ）」を押すと対象機器の診断イベントが表示されます。"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 8)
            } else {
                LazyVStack(alignment: .leading, spacing: 6) {
                    ForEach(model.diagnostics.recent.reversed()) { event in
                        DiagnosticEventRowView(event: event)
                    }
                }
            }
        }
        .m785Card()
    }

    private var honestyNoticeCard: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "info.circle")
                .foregroundStyle(M785Theme.tealAccent)
            Text(L10n.text("ここでの表示はお使いの Mac で現在取得できている診断状態のみを示します。未接続時や権限未許可時は変換を実行せず、実機動作の確認を自動で完了扱いにしません。"))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .m785Card(padding: 12)
    }

    private var permissionSummary: String {
        if model.isAccessibilityTrusted && model.isInputMonitoringGranted {
            return L10n.text("許可済み")
        }
        return L10n.text("要確認")
    }

    private var missingPermissionsDetail: String {
        if case let .needsPermission(missing) = model.diagnostics.state, !missing.isEmpty {
            let names = missing.map(\.title).sorted().joined(separator: L10n.text("・"))
            return L10n.text("不足: \(names)")
        }
        return L10n.text("アクセシビリティ / 入力監視")
    }
}

/// 診断メトリクス1項目を表示するカード。
struct DiagnosticMetricCard: View {
    let title: String
    let value: String
    let detail: String
    let accent: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.title3.weight(.bold))
                .foregroundStyle(accent)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(detail)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .m785Card(padding: 12)
    }
}

/// 診断イベントログの1行。
struct DiagnosticEventRowView: View {
    let event: DiagnosticEvent

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(event.time, format: .dateTime.hour().minute().second())
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 64, alignment: .leading)

            Text(event.source.label)
                .font(.caption2.weight(.semibold))
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Capsule().fill(event.source.color.opacity(0.16)))
                .foregroundStyle(event.source.color)

            Text(event.summary)
                .font(.caption)
                .lineLimit(2)

            Spacer()
        }
        .padding(.vertical, 2)
    }
}

/// macOS 権限ガイド・設定 JSON 入出力・未確認ハードウェア機能の説明画面。
struct PermissionsAndInfoView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                LanguageSettingsView(model: model)
                // 起動時の動作設定カードを表示する
                StartupSettingsView(model: model)
                Text(L10n.text("権限・設定管理・対応範囲"))
                    .font(.title3.weight(.bold))

                permissionsCard
                settingsFileCard
                HardwareLimitsCard()
            }
            .padding(20)
        }
    }

    private var permissionsCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(L10n.text("macOS 権限の設定"), systemImage: "lock.shield")
                .font(.headline)

            Text(L10n.text("M785 Control は起動時に権限を自動要求しません。変換や入力確認を使う場合にのみ、下のボタンからユーザーご自身で許可してください。"))
                .font(.caption)
                .foregroundStyle(.secondary)

            PermissionStatusRow(
                title: L10n.text("アクセシビリティ"),
                description: L10n.text("ボタン割り当てのキー送信・システム操作の実行に必要です。"),
                granted: model.isAccessibilityTrusted,
                requestTitle: L10n.text("許可ダイアログを表示"),
                onRequest: { model.requestAccessibilityPermission() },
                onOpenSettings: { model.openAccessibilitySystemSettings() }
            )

            Divider()

            PermissionStatusRow(
                title: L10n.text("入力監視"),
                description: L10n.text("M785DR のボタン入力を識別して診断・変換するために必要です。"),
                granted: model.isInputMonitoringGranted,
                requestTitle: L10n.text("許可を要求"),
                onRequest: { model.requestInputMonitoringPermission() },
                onOpenSettings: { model.openInputMonitoringSystemSettings() }
            )
        }
        .m785Card()
    }

    private var settingsFileCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(L10n.text("設定ファイル（JSON）"), systemImage: "doc.text")
                .font(.headline)

            VStack(alignment: .leading, spacing: 2) {
                Text(L10n.text("保存先パス"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(model.settingsFileURL.path)
                    .font(.caption.monospaced())
                    .textSelection(.enabled)
            }

            HStack(spacing: 10) {
                Button(L10n.text("設定を保存")) {
                    model.saveCurrentSettingsExplicitly()
                }
                .buttonStyle(.borderedProminent)
                .tint(M785Theme.tealAccent)

                Button(L10n.text("JSON をインポート…")) {
                    model.beginImportSettings()
                }

                Button(L10n.text("JSON を書き出し…")) {
                    model.exportSettings()
                }

                Spacer()

                Button(L10n.text("初期設定に戻す"), role: .destructive) {
                    model.requestResetDefaults()
                }
            }

            Text(L10n.text("すべての保存とインポートは検証を通過した場合のみ反映されます。ネットワーク送信やクラウド同期は行いません。"))
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .m785Card()
    }
}

/// 個別の権限状態と操作ボタンを並べる行。
struct PermissionStatusRow: View {
    let title: String
    let description: String
    let granted: Bool
    let requestTitle: String
    let onRequest: () -> Void
    let onOpenSettings: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: granted ? "checkmark.seal.fill" : "exclamationmark.shield")
                .font(.title3)
                .foregroundStyle(granted ? M785Theme.tealAccent : M785Theme.warningAmber)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                    Text(granted ? L10n.text("許可済み") : L10n.text("未許可"))
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Capsule().fill((granted ? M785Theme.tealAccent : M785Theme.warningAmber).opacity(0.18)))
                        .foregroundStyle(granted ? M785Theme.tealAccent : M785Theme.warningAmber)
                }
                Text(description)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button(requestTitle, action: onRequest)
                .controlSize(.small)
            Button(L10n.text("システム設定を開く"), action: onOpenSettings)
                .controlSize(.small)
        }
    }
}

/// 未確認ハードウェア機能とこのアプリの対応範囲を明記するカード。
struct HardwareLimitsCard: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(L10n.text("未確認のハードウェア機能と対応範囲"), systemImage: "wrench.and.screwdriver")
                .font(.headline)

            ForEach(HardwareFeature.allCases, id: \.self) { feature in
                HStack {
                    Text(feature.title)
                        .font(.subheadline.weight(.medium))
                    Spacer()
                    Text(L10n.text("未確認のため操作非対応"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Divider()

            Text(L10n.text("・複数 PC 間の自動切替（Flow 相当）や機械式ホイールのハードウェア制御は、この Mac 単体での同等動作を保証しません。"))
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(L10n.text("・本アプリは完全ローカルで動作し、外部サーバーへの通信やクラウドアカウント連携を行いません。"))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .m785Card()
    }
}

private extension Permission {
    var title: String {
        switch self {
        case .accessibility: L10n.text("アクセシビリティ")
        case .inputMonitoring: L10n.text("入力監視")
        case .postEvent: L10n.text("イベント送信")
        }
    }
}

private extension HardwareFeature {
    var title: String {
        switch self {
        case .hardwareDPI: L10n.text("ハードウェア DPI 切替")
        case .battery: L10n.text("電池残量の取得")
        case .firmwareUpdate: L10n.text("ファームウェア更新")
        }
    }
}

private extension DiagnosticEvent.Source {
    var label: String {
        switch self {
        case .hid: "HID"
        case .tap: "TAP"
        case .correlation: L10n.text("照合")
        case .action: L10n.text("実行")
        }
    }

    var color: Color {
        switch self {
        case .hid: M785Theme.tealAccent
        case .tap: .blue
        case .correlation: M785Theme.warningAmber
        case .action: .green
        }
    }
}

/// 操作の動作テストコントローラの最新サマリーと直近8件のログを監視して表示するビュー。
private struct ActionVerificationStatusView: View {
    @ObservedObject var controller: ActionVerificationWindowController

    var body: some View {
        let recentLogs = Array(controller.log.suffix(8))
        if !controller.summary.isEmpty || !recentLogs.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Divider()
                if !controller.summary.isEmpty {
                    Text(controller.summary)
                        .font(.subheadline.weight(.medium))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                }
                if !recentLogs.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(recentLogs.enumerated()), id: \.offset) { _, entry in
                            Text(entry)
                                .font(.system(.caption, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .textSelection(.enabled)
                        }
                    }
                    .padding(10)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(.background)
                    )
                }
            }
        }
    }
}
