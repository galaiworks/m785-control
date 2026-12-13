import AppKit
import M785Core
import SwiftUI

/// サイドバーとメインコンテンツを統合するルート設定画面。
struct MainSettingsView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        NavigationSplitView {
            SidebarView(model: model)
                .navigationSplitViewColumnWidth(min: 220, ideal: 245, max: 290)
        } detail: {
            VStack(spacing: 0) {
                ConnectionStatusHeaderCard(model: model)
                    .padding([.top, .horizontal], 18)
                    .padding(.bottom, 10)

                StatusBannersStack(model: model)
                    .padding(.horizontal, 18)

                Divider()
                    .padding(.top, 6)

                detailContent
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .background(Color(nsColor: .windowBackgroundColor))
        }
        .alert(
            confirmationTitle,
            isPresented: confirmationPresentedBinding,
            presenting: model.pendingConfirmation
        ) { pending in
            Button(L10n.text("キャンセル"), role: .cancel) {
                model.cancelPendingAction()
            }
            Button(confirmButtonTitle(for: pending), role: .destructive) {
                model.confirmPendingAction()
            }
        } message: { pending in
            Text(confirmationMessage(for: pending))
        }
    }

    @ViewBuilder
    private var detailContent: some View {
        switch model.selectedSection {
        case .buttons:
            ButtonsSettingsView(model: model)
        case .scrollPointer:
            ScrollPointerSettingsView(model: model)
        case .radialMenus:
            RadialMenusSettingsView(model: model)
        case .diagnostics:
            DiagnosticsView(model: model)
        case .permissions:
            PermissionsAndInfoView(model: model)
        }
    }

    private var confirmationPresentedBinding: Binding<Bool> {
        Binding(
            get: { model.pendingConfirmation != nil },
            set: { isPresented in
                if !isPresented {
                    model.cancelPendingAction()
                }
            }
        )
    }

    private var confirmationTitle: String {
        switch model.pendingConfirmation {
        case .importSettings: L10n.text("設定をインポートしますか？")
        case .resetDefaults: L10n.text("初期設定に戻しますか？")
        case nil: ""
        }
    }

    private func confirmButtonTitle(for pending: PendingConfirmation) -> String {
        switch pending {
        case .importSettings: L10n.text("上書きしてインポート")
        case .resetDefaults: L10n.text("初期設定に戻す")
        }
    }

    private func confirmationMessage(for pending: PendingConfirmation) -> String {
        switch pending {
        case let .importSettings(url, _):
            return L10n.text("「\(url.lastPathComponent)」の内容で現在の設定を置き換えて保存します。")
        case .resetDefaults:
            return L10n.text("すべてのプロファイルと割り当てを初期状態（変換無効）に戻して保存します。")
        }
    }
}

/// 左サイドバー：機能セクション切替とプロファイル一覧をまとめる。
struct SidebarView: View {
    @ObservedObject var model: AppModel
    @State private var renamingProfile: Profile?
    @State private var renameDraft: String = ""

    var body: some View {
        List {
            Section(L10n.text("設定メニュー")) {
                ForEach(AppSection.allCases) { section in
                    Button {
                        model.selectedSection = section
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: section.symbolName)
                                .frame(width: 18)
                                .foregroundStyle(
                                    model.selectedSection == section ? M785Theme.tealAccent : .secondary
                                )
                            Text(section.title)
                                .fontWeight(model.selectedSection == section ? .semibold : .regular)
                            Spacer()
                        }
                        .padding(.vertical, 3)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(model.selectedSection == section ? M785Theme.tealAccent.opacity(0.16) : Color.clear)
                    )
                }
            }

            Section {
                ForEach(model.settings.profiles) { profile in
                    ProfileSidebarRow(
                        profile: profile,
                        isSelected: model.selectedProfile.id == profile.id,
                        onSelect: {
                            model.selectedProfileID = profile.id
                        },
                        onRename: {
                            renamingProfile = profile
                            renameDraft = profile.name
                        },
                        onDelete: {
                            model.deleteProfile(id: profile.id)
                        }
                    )
                }
            } header: {
                HStack {
                    Text(L10n.text("プロファイル（\(model.settings.profiles.count)/\(SettingsLimits.maxProfiles)）"))
                    Spacer()
                    Button {
                        model.addProfileFromAppPicker()
                    } label: {
                        Image(systemName: "plus")
                    }
                    .buttonStyle(.borderless)
                    .help(L10n.text("アプリ別プロファイルを追加"))
                    .disabled(model.settings.profiles.count >= SettingsLimits.maxProfiles)
                }
            }
        }
        .listStyle(.sidebar)
        .sheet(item: $renamingProfile) { profile in
            ProfileRenameSheet(
                originalName: profile.name,
                draftName: $renameDraft,
                onCancel: { renamingProfile = nil },
                onCommit: {
                    model.renameProfile(id: profile.id, to: renameDraft)
                    renamingProfile = nil
                }
            )
        }
    }
}

/// サイドバー内の1プロファイル行。
struct ProfileSidebarRow: View {
    let profile: Profile
    let isSelected: Bool
    let onSelect: () -> Void
    let onRename: () -> Void
    let onDelete: () -> Void

    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: 8) {
                Image(systemName: profile.bundleID == nil ? "globe" : "app.badge")
                    .foregroundStyle(isSelected ? M785Theme.tealAccent : .secondary)
                    .frame(width: 16)
                VStack(alignment: .leading, spacing: 1) {
                    Text(LocalizedUserNames.profile(profile))
                        .lineLimit(1)
                        .fontWeight(isSelected ? .semibold : .regular)
                    if let bundleID = profile.bundleID {
                        Text(bundleID)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    } else {
                        Text(L10n.text("既定（削除不可）"))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
            }
            .padding(.vertical, 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(isSelected ? M785Theme.deepNavy.opacity(0.14) : Color.clear)
        )
        .contextMenu {
            Button(L10n.text("名前を変更")) { onRename() }
            if profile.bundleID != nil {
                Divider()
                Button(L10n.text("削除"), role: .destructive) { onDelete() }
            }
        }
    }
}

/// プロファイル名変更用の軽量シート。
struct ProfileRenameSheet: View {
    let originalName: String
    @Binding var draftName: String
    let onCancel: () -> Void
    let onCommit: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L10n.text("プロファイル名を変更"))
                .font(.headline)
            Text(L10n.text("対象: \(originalName)"))
                .font(.caption)
                .foregroundStyle(.secondary)
            TextField(L10n.text("プロファイル名"), text: $draftName)
                .textFieldStyle(.roundedBorder)
                .onSubmit(onCommit)
            HStack {
                Spacer()
                Button(L10n.text("キャンセル"), action: onCancel)
                Button(L10n.text("変更"), action: onCommit)
                    .buttonStyle(.borderedProminent)
                    .tint(M785Theme.tealAccent)
            }
        }
        .padding(20)
        .frame(width: 340)
    }
}

/// 画面上部の濃紺・青緑アクセント接続カード。
struct ConnectionStatusHeaderCard: View {
    @ObservedObject var model: AppModel

    var body: some View {
        HStack(spacing: 16) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(M785Theme.brightTeal.opacity(0.18))
                    .frame(width: 48, height: 48)
                Image(systemName: model.diagnostics.deviceConnected ? "computermouse.fill" : "computermouse")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(model.diagnostics.deviceConnected ? M785Theme.brightTeal : .white.opacity(0.75))
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text("M785 Control")
                        .font(.title3.weight(.bold))
                        .foregroundStyle(.white)
                    statusBadge
                }
                Text(subtitleText)
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.82))
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 6) {
                Toggle(isOn: enabledBinding) {
                    Text(model.settings.enabled ? L10n.text("変換: 有効") : L10n.text("変換: 一時停止"))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                }
                .toggleStyle(.switch)
                .tint(M785Theme.brightTeal)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Text(L10n.text("編集中プロファイル: \(LocalizedUserNames.profile(model.selectedProfile))"))
                        Image(systemName: "questionmark.circle")
                            .accessibilityLabel(L10n.text("編集中プロファイルのヘルプ"))
                            .help(L10n.text("ここは編集対象です。アプリ別の割り当ては、そのアプリを前面にしたときに適用されます。"))
                    }
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.75))
                    if model.selectedProfile.bundleID != nil {
                        Text(L10n.text("この設定は対象アプリを前面にしたときに適用されます"))
                            .font(.caption2)
                            .foregroundStyle(.white.opacity(0.75))
                    }
                }
            }
        }
        .padding(16)
        .background(
            LinearGradient(
                colors: [M785Theme.deepNavy, M785Theme.slateNavy],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(M785Theme.brightTeal.opacity(0.35), lineWidth: 1)
        )
    }

    private var enabledBinding: Binding<Bool> {
        Binding(
            get: { model.settings.enabled },
            set: { newValue in
                Task {
                    await model.setEnabled(newValue)
                }
            }
        )
    }

    private var statusBadge: some View {
        let label: String
        let color: Color
        if model.diagnostics.deviceConnected {
            label = L10n.text("M785DR 接続中")
            color = M785Theme.brightTeal
        } else {
            label = L10n.text("M785DR 未接続")
            color = M785Theme.warningAmber
        }
        return Text(label)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Capsule().fill(color.opacity(0.24)))
            .foregroundStyle(.white)
    }

    private var subtitleText: String {
        if model.settings.enabled && model.isEngineRunning {
            return L10n.text("ボタン割り当てとスクロール変換が有効です（VID 0x32C2 / PID 0x0012）")
        }
        if model.isEngineRunning {
            return L10n.text("診断用の読み取り確認を実行中です。変換は一時停止しています。")
        }
        return L10n.text("状態: \(model.diagnostics.state.title)（変換を有効にするまで全ボタンは通常動作です）")
    }
}

/// 読込エラー・検証エラー・完了通知を表示するバナー群。
struct StatusBannersStack: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(spacing: 8) {
            if let loadError = model.loadErrorMessage {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(M785Theme.warningAmber)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(L10n.text("既存設定ファイルを保護しています"))
                            .font(.subheadline.weight(.semibold))
                        Text(loadError.text)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        HStack(spacing: 8) {
                            Button(L10n.text("再読み込み")) {
                                model.reloadSettingsFromDisk()
                            }
                            .controlSize(.small)
                            Button(L10n.text("現在の設定で上書き保存")) {
                                model.saveCurrentSettingsExplicitly()
                            }
                            .controlSize(.small)
                            .buttonStyle(.borderedProminent)
                            .tint(M785Theme.tealAccent)
                        }
                        .padding(.top, 2)
                    }
                    Spacer()
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 10).fill(M785Theme.warningAmber.opacity(0.12)))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(M785Theme.warningAmber.opacity(0.45), lineWidth: 1))
            }

            if let validationError = model.validationErrorMessage {
                HStack(spacing: 10) {
                    Image(systemName: "xmark.octagon.fill")
                        .foregroundStyle(M785Theme.dangerRed)
                    Text(validationError.text)
                        .font(.caption)
                    Spacer()
                    Button(L10n.text("閉じる")) {
                        model.dismissValidationError()
                    }
                    .controlSize(.small)
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 10).fill(M785Theme.dangerRed.opacity(0.12)))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(M785Theme.dangerRed.opacity(0.4), lineWidth: 1))
            }

            if let info = model.infoBannerMessage {
                HStack(spacing: 10) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(M785Theme.tealAccent)
                    Text(info.text)
                        .font(.caption)
                    Spacer()
                    Button(L10n.text("閉じる")) {
                        model.dismissInfoBanner()
                    }
                    .controlSize(.small)
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 10).fill(M785Theme.tealAccent.opacity(0.12)))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(M785Theme.tealAccent.opacity(0.35), lineWidth: 1))
            }
        }
    }
}

/// ボタン1〜8の図解・一覧・アクション編集画面。
struct ButtonsSettingsView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        HStack(spacing: 16) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    MouseSchematicView(
                        selectedButton: model.selectedButton,
                        recentPressedButton: model.recentPressedButton,
                        onSelect: { model.selectedButton = $0 }
                    )

                    LastPressedAssistantCard(model: model)

                    VStack(alignment: .leading, spacing: 6) {
                        Text(L10n.text("ボタン一覧（1〜8）"))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                        ForEach(PhysicalButton.allCases) { button in
                            ButtonListRowView(
                                button: button,
                                actionTitle: model.action(for: button).title,
                                isSelected: model.selectedButton == button,
                                isRecentlyPressed: model.isRecentlyPressed(button),
                                onSelect: { model.selectedButton = button }
                            )
                        }
                    }
                }
                .padding(16)
            }
            .frame(width: 320)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(model.selectedButton.title)
                                .font(.title3.weight(.bold))
                            Text(L10n.text("ボタン識別番号: \(model.selectedButton.rawValue)（プロファイル: \(LocalizedUserNames.profile(model.selectedProfile))）"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if model.selectedProfile.bundleID != nil {
                            Button(L10n.text("共通設定を使う")) {
                                model.inheritAction(for: model.selectedButton)
                            }
                            .controlSize(.small)
                        }
                        if model.action(for: model.selectedButton) != .passthrough {
                            Button(L10n.text("通常動作に戻す")) {
                                model.updateAction(.passthrough, for: model.selectedButton)
                            }
                            .controlSize(.small)
                        }
                    }

                    ActionEditorView(
                        action: model.action(for: model.selectedButton),
                        context: .topLevel,
                        availableMenus: model.settings.menus,
                        onCreateDefaultMenu: { model.ensureDefaultRadialMenuID() },
                        onChange: { updated in
                            model.updateAction(updated, for: model.selectedButton)
                        }
                    )
                    .m785Card()
                }
                .padding(18)
            }
            .frame(maxWidth: .infinity)
        }
    }
}

/// 対象機器で直近に押されたボタンを強調表示し、ボタン選択を補助するカード。
struct LastPressedAssistantCard: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // いま押したボタンの確認ヘッダーと、入力確認・変換の停止/開始ボタンを表示する
            HStack {
                Label(L10n.text("いま押したボタンの確認"), systemImage: "hand.tap")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(M785Theme.tealAccent)

                Image(systemName: "questionmark.circle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(L10n.text("入力確認のヘルプ"))
                    .help(L10n.text("入力確認はボタンの番号を調べるための機能で、割り当てを実行しません。割り当てを試すには右上の「変換」を有効にしてください。"))

                Spacer()

                if model.isEngineRunning {
                    Button(model.settings.enabled ? L10n.text("変換を停止") : L10n.text("入力確認を停止")) {
                        model.stopInputCheck()
                    }
                    .controlSize(.mini)
                } else {
                    Button(L10n.text("入力確認（変換オフ）")) {
                        Task {
                            await model.startInputCheck()
                        }
                    }
                    .controlSize(.mini)
                    .buttonStyle(.borderedProminent)
                    .tint(M785Theme.tealAccent)
                    .help(L10n.text("入力確認はボタンの番号を調べるための機能で、割り当てを実行しません。割り当てを試すには右上の「変換」を有効にしてください。"))
                }
            }

            // 現在のモードが割り当て実行か番号識別のみかを補足表示する
            Text(
                model.settings.enabled
                    ? L10n.text("割り当てが有効です。ボタンを押すと設定した操作を実行します。")
                    : L10n.text("入力確認は番号の識別だけです。割り当てを試すには右上の「変換」を有効にしてください。")
            )
            .font(.caption2)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)

            if let lastButton = model.diagnostics.lastButton {
                HStack(spacing: 8) {
                    Text(lastButton.title)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(model.isRecentlyPressed(lastButton) ? M785Theme.tealAccent : .primary)
                    if let time = model.diagnostics.lastButtonTime {
                        Text(time, format: .dateTime.hour().minute().second())
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(L10n.text("選択")) {
                        model.selectedButton = lastButton
                    }
                    .controlSize(.small)
                }
            } else {
                Text(L10n.text("物理配置の推測は行わず、対象機器の押下検出時に番号を強調表示します。"))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .m785Card(padding: 12)
    }
}

/// SwiftUI 図形のみで描く M785 Control 独自のマウス概念図（1〜8の番号選択・押下強調対応）。
struct MouseSchematicView: View {
    let selectedButton: PhysicalButton
    let recentPressedButton: PhysicalButton?
    let onSelect: (PhysicalButton) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(L10n.text("ボタン選択ガイド"))
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text(L10n.text("標準名（仮）: 1〜3 / 番号: 4〜8"))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            Text(L10n.text("配置図は仮。押して識別番号を確認してください"))
                .font(.caption2)
                .foregroundStyle(.secondary)

            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [M785Theme.deepNavy.opacity(0.92), M785Theme.slateNavy.opacity(0.88)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(height: 170)

                // 上面シルエットの幾何学図形
                ZStack {
                    Capsule()
                        .fill(Color.white.opacity(0.08))
                        .frame(width: 96, height: 140)
                        .overlay(
                            Capsule()
                                .stroke(M785Theme.brightTeal.opacity(0.45), lineWidth: 1.5)
                        )

                    // 左右クリック境界線
                    Rectangle()
                        .fill(Color.white.opacity(0.18))
                        .frame(width: 1, height: 48)
                        .offset(y: -44)

                    // ホイール表現
                    Capsule()
                        .fill(M785Theme.brightTeal.opacity(0.55))
                        .frame(width: 12, height: 28)
                        .offset(y: -38)

                    buttonPin(.b1, offset: CGSize(width: -26, height: -42))
                    buttonPin(.b2, offset: CGSize(width: 26, height: -42))
                    buttonPin(.b3, offset: CGSize(width: 0, height: -38))
                    buttonPin(.b4, offset: CGSize(width: -68, height: -18))
                    buttonPin(.b5, offset: CGSize(width: -68, height: 14))
                    buttonPin(.b6, offset: CGSize(width: 68, height: -18))
                    buttonPin(.b7, offset: CGSize(width: 68, height: 14))
                    buttonPin(.b8, offset: CGSize(width: 0, height: 34))
                }
            }
        }
        .m785Card(padding: 12)
    }

    private func buttonPin(_ button: PhysicalButton, offset: CGSize) -> some View {
        let isSelected = selectedButton == button
        let isPressed = recentPressedButton == button

        return Button {
            onSelect(button)
        } label: {
            Text("\(button.rawValue)")
                .font(.caption.weight(.bold))
                .foregroundStyle(isSelected || isPressed ? M785Theme.deepNavy : .white)
                .frame(width: 24, height: 24)
                .background(
                    Circle()
                        .fill(
                            isPressed
                                ? M785Theme.warningAmber
                                : (isSelected ? M785Theme.brightTeal : Color.white.opacity(0.18))
                        )
                )
                .overlay(
                    Circle()
                        .stroke(isPressed ? Color.white : M785Theme.brightTeal.opacity(0.8), lineWidth: isSelected || isPressed ? 2 : 1)
                )
        }
        .buttonStyle(.plain)
        .offset(offset)
        .help(button.title)
    }
}

/// ボタン一覧の1行。
struct ButtonListRowView: View {
    let button: PhysicalButton
    let actionTitle: String
    let isSelected: Bool
    let isRecentlyPressed: Bool
    let onSelect: () -> Void

    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: 10) {
                Text("\(button.rawValue)")
                    .font(.caption.weight(.bold))
                    .frame(width: 22, height: 22)
                    .background(
                        Circle().fill(
                            isRecentlyPressed
                                ? M785Theme.warningAmber
                                : (isSelected ? M785Theme.tealAccent : Color.secondary.opacity(0.18))
                        )
                    )
                    .foregroundStyle(isSelected || isRecentlyPressed ? .white : .primary)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(button.title)
                            .font(.subheadline.weight(.medium))
                        if isRecentlyPressed {
                            Text(L10n.text("いま押したボタン"))
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1)
                                .background(Capsule().fill(M785Theme.warningAmber.opacity(0.22)))
                                .foregroundStyle(M785Theme.warningAmber)
                        }
                    }
                    Text(actionTitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(isSelected ? M785Theme.tealAccent.opacity(0.14) : M785Theme.cardBackground)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .stroke(
                        isRecentlyPressed
                            ? M785Theme.warningAmber
                            : (isSelected ? M785Theme.tealAccent : M785Theme.cardBorder),
                        lineWidth: isSelected || isRecentlyPressed ? 1.5 : 1
                    )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// スクロール設定とソフトウェアポインター倍率の設定画面。
struct ScrollPointerSettingsView: View {
    @ObservedObject var model: AppModel
    @State private var scrollSpeedDraft: Double = 1.0
    @State private var pointerSpeedDraft: Double = 1.0

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text(L10n.text("スクロール・ポインター（\(LocalizedUserNames.profile(model.selectedProfile))）"))
                    .font(.title3.weight(.bold))

                scrollCard
                pointerCard
            }
            .padding(20)
        }
        .onAppear {
            syncDrafts()
        }
        .onChange(of: model.selectedProfile) { _, _ in
            syncDrafts()
        }
    }

    private var scrollCard: some View {
        let current = model.selectedProfile.scroll

        return VStack(alignment: .leading, spacing: 14) {
            Label(L10n.text("スクロール設定"), systemImage: "arrow.up.and.down.circle")
                .font(.headline)

            Toggle(
                L10n.text("縦スクロールの方向を反転する"),
                isOn: Binding(
                    get: { current.invertVertical },
                    set: { value in
                        var updated = current
                        updated.invertVertical = value
                        model.updateScroll(updated)
                    }
                )
            )

            Toggle(
                L10n.text("横スクロールの方向を反転する"),
                isOn: Binding(
                    get: { current.invertHorizontal },
                    set: { value in
                        var updated = current
                        updated.invertHorizontal = value
                        model.updateScroll(updated)
                    }
                )
            )

            Toggle(
                L10n.text("滑らかスクロールを有効にする"),
                isOn: Binding(
                    get: { current.smooth },
                    set: { value in
                        var updated = current
                        updated.smooth = value
                        model.updateScroll(updated)
                    }
                )
            )

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(L10n.text("スクロール倍率"))
                    Spacer()
                    Text(String(format: "%.2f×", scrollSpeedDraft))
                        .monospacedDigit()
                        .fontWeight(.semibold)
                }
                Slider(value: $scrollSpeedDraft, in: 0.25...4.0, step: 0.05) { editing in
                    if !editing {
                        var updated = current
                        updated.speed = (scrollSpeedDraft * 100).rounded() / 100
                        model.updateScroll(updated)
                    }
                }
                HStack {
                    Text(L10n.text("0.25×（ゆっくり）")).font(.caption2).foregroundStyle(.secondary)
                    Spacer()
                    Button(L10n.text("1.00× に戻す")) {
                        scrollSpeedDraft = 1.0
                        var updated = current
                        updated.speed = 1.0
                        model.updateScroll(updated)
                    }
                    .controlSize(.mini)
                    Spacer()
                    Text(L10n.text("4.00×（速い）")).font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
        .m785Card()
    }

    private var pointerCard: some View {
        let current = model.selectedProfile.pointer

        return VStack(alignment: .leading, spacing: 14) {
            Label(L10n.text("ポインター速度"), systemImage: "cursorarrow.motionlines")
                .font(.headline)

            Text(L10n.text("UGREENマウスのOS側の感度を調整します。小さくすると遅くなり、1.00で元の感度に戻ります。移動距離の厳密な倍率ではありません。"))
                .font(.caption)
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(L10n.text("感度係数"))
                    Spacer()
                    Text(String(format: "%.2f×", pointerSpeedDraft))
                        .monospacedDigit()
                        .fontWeight(.semibold)
                }
                Slider(value: $pointerSpeedDraft, in: 0.10...2.00, step: 0.05) { editing in
                    if !editing {
                        var updated = current
                        updated.speed = (pointerSpeedDraft * 100).rounded() / 100
                        model.updatePointer(updated)
                    }
                }
                HStack {
                    Text("0.10×").font(.caption2).foregroundStyle(.secondary)
                    Spacer()
                    Button(L10n.text("1.00× に戻す")) {
                        pointerSpeedDraft = 1.0
                        model.updatePointer(PointerSettings(speed: 1.0))
                    }
                    .controlSize(.mini)
                    Spacer()
                    Text("2.00×").font(.caption2).foregroundStyle(.secondary)
                }
            }

            // ネイティブ側のポインター速度適用に失敗した場合のみ警告文を表示する
            if model.diagnostics.pointerAdjustmentFailed {
                Text(L10n.text("ポインター速度を適用できませんでした。設定または競合を確認してください。"))
                    .font(.caption)
                    .foregroundStyle(M785Theme.warningAmber)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .m785Card()
    }

    private func syncDrafts() {
        scrollSpeedDraft = model.selectedProfile.scroll.speed
        pointerSpeedDraft = model.selectedProfile.pointer.speed
    }
}

/// 放射状のアクションメニュー（2〜8項目）を作成・編集する画面。
struct RadialMenusSettingsView: View {
    @ObservedObject var model: AppModel
    @State private var selectedMenuID: RadialMenuID?

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(L10n.text("メニュー一覧"))
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Button {
                        model.addRadialMenu()
                        selectedMenuID = model.settings.menus.last?.id
                    } label: {
                        Label(L10n.text("追加"), systemImage: "plus")
                    }
                    .controlSize(.small)
                }
                .padding([.top, .horizontal], 14)

                List(selection: $selectedMenuID) {
                    ForEach(Array(model.settings.menus.enumerated()), id: \.element.id) { index, menu in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(L10n.text("アクションメニュー \(index + 1)"))
                                    .font(.subheadline.weight(.medium))
                                Text(L10n.text("\(menu.items.count) 項目"))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                        .tag(menu.id)
                    }
                }
                .listStyle(.inset)
            }
            .frame(width: 220)

            Divider()

            if let activeMenu = currentSelectedMenu {
                RadialMenuDetailEditorView(
                    menu: activeMenu,
                    onUpdate: { model.updateRadialMenu($0) },
                    onDelete: {
                        model.deleteRadialMenu(id: activeMenu.id)
                        selectedMenuID = model.settings.menus.first?.id
                    }
                )
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "circle.grid.cross")
                        .font(.largeTitle)
                        .foregroundStyle(.secondary)
                    Text(L10n.text("アクションメニューがありません"))
                        .font(.headline)
                    Button(L10n.text("新しいメニューを作成")) {
                        model.addRadialMenu()
                        selectedMenuID = model.settings.menus.first?.id
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(M785Theme.tealAccent)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onAppear {
            if selectedMenuID == nil {
                selectedMenuID = model.settings.menus.first?.id
            }
        }
        .onChange(of: model.settings.menus) { _, menus in
            if let id = selectedMenuID, !menus.contains(where: { $0.id == id }) {
                selectedMenuID = menus.first?.id
            } else if selectedMenuID == nil {
                selectedMenuID = menus.first?.id
            }
        }
    }

    private var currentSelectedMenu: RadialMenu? {
        if let id = selectedMenuID, let found = model.settings.menus.first(where: { $0.id == id }) {
            return found
        }
        return model.settings.menus.first
    }
}

/// 選択された1つのアクションメニューに含まれる2〜8項目を編集するビュー。
struct RadialMenuDetailEditorView: View {
    let menu: RadialMenu
    let onUpdate: (RadialMenu) -> Void
    let onDelete: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.text("アクションメニュー編集"))
                            .font(.title3.weight(.bold))
                        Text(L10n.text("項目数: \(menu.items.count)（\(SettingsLimits.radialItemsRange.lowerBound)〜\(SettingsLimits.radialItemsRange.upperBound)項目）。メニュー項目内にジェスチャーや入れ子の放射メニューは設定できません。"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(L10n.text("項目を追加")) {
                        var updated = menu
                        updated.items.append(
                            RadialItem(
                                title: "項目 \(updated.items.count + 1)",
                                symbolName: "star",
                                action: .passthrough
                            )
                        )
                        onUpdate(updated)
                    }
                    .disabled(menu.items.count >= SettingsLimits.radialItemsRange.upperBound)

                    Button(L10n.text("メニューを削除"), role: .destructive, action: onDelete)
                }

                ForEach(Array(menu.items.enumerated()), id: \.element.id) { index, item in
                    RadialItemEditorCard(
                        index: index,
                        item: item,
                        canDelete: menu.items.count > SettingsLimits.radialItemsRange.lowerBound,
                        onUpdate: { updatedItem in
                            var updated = menu
                            updated.items[index] = updatedItem
                            onUpdate(updated)
                        },
                        onDelete: {
                            var updated = menu
                            updated.items.remove(at: index)
                            onUpdate(updated)
                        }
                    )
                }
            }
            .padding(18)
        }
    }
}

/// 放射メニュー内の個別項目を編集するカード。
struct RadialItemEditorCard: View {
    let index: Int
    let item: RadialItem
    let canDelete: Bool
    let onUpdate: (RadialItem) -> Void
    let onDelete: () -> Void

    @State private var titleDraft: String = ""
    @State private var symbolDraft: String = ""

    private static let presetSymbols: [String] = [
        "doc.on.doc", "doc.on.clipboard", "rectangle.3.group", "camera",
        "arrow.left", "arrow.right", "speaker.wave.2", "playpause",
        "magnifyingglass", "folder", "terminal", "star"
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(L10n.text("項目 \(index + 1)"))
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Button(role: .destructive, action: onDelete) {
                    Image(systemName: "trash")
                }
                .buttonStyle(.borderless)
                .disabled(!canDelete)
            }

            HStack(spacing: 10) {
                TextField(L10n.text("表示名"), text: $titleDraft)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(commitTitleAndSymbol)

                Menu {
                    ForEach(Self.presetSymbols, id: \.self) { symbol in
                        Button {
                            symbolDraft = symbol
                            commitTitleAndSymbol()
                        } label: {
                            Label(symbol, systemImage: symbol)
                        }
                    }
                } label: {
                    Label(
                        symbolDraft.isEmpty ? L10n.text("アイコン") : symbolDraft,
                        systemImage: symbolDraft.isEmpty ? "circle" : symbolDraft
                    )
                    .frame(width: 150)
                }

                Button(L10n.text("名前を反映"), action: commitTitleAndSymbol)
                    .controlSize(.small)
            }

            ActionEditorView(
                action: item.action,
                context: .radialItem,
                availableMenus: [],
                onCreateDefaultMenu: { nil },
                onChange: { newAction in
                    var updated = item
                    updated.action = newAction
                    onUpdate(updated)
                }
            )
        }
        .m785Card(padding: 14)
        .onAppear {
            titleDraft = item.title
            symbolDraft = item.symbolName ?? ""
        }
        .onChange(of: item) { _, latest in
            titleDraft = latest.title
            symbolDraft = latest.symbolName ?? ""
        }
    }

    private func commitTitleAndSymbol() {
        var updated = item
        updated.title = titleDraft
        updated.symbolName = symbolDraft.isEmpty ? nil : symbolDraft
        onUpdate(updated)
    }
}
