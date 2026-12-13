import AppKit
import ApplicationServices
import CoreGraphics
import Foundation
import M785Core
import SwiftUI
import UniformTypeIdentifiers

/// サイドバーで切り替える設定画面のセクション。
enum AppSection: String, CaseIterable, Identifiable {
    case buttons
    case scrollPointer
    case radialMenus
    case diagnostics
    case permissions

    var id: String { rawValue }

    var title: String {
        switch self {
        case .buttons: L10n.text("ボタン割り当て")
        case .scrollPointer: L10n.text("スクロール・ポインター")
        case .radialMenus: L10n.text("アクションメニュー")
        case .diagnostics: L10n.text("診断・入力確認")
        case .permissions: L10n.text("権限・設定管理")
        }
    }

    var symbolName: String {
        switch self {
        case .buttons: "computermouse"
        case .scrollPointer: "arrow.up.and.down.circle"
        case .radialMenus: "circle.grid.cross"
        case .diagnostics: "waveform.path.ecg"
        case .permissions: "lock.shield"
        }
    }
}

/// ユーザーが明示的に選択した破壊的操作の確認対象。
enum PendingConfirmation: Identifiable {
    case importSettings(url: URL, settings: AppSettings)
    case resetDefaults

    var id: String {
        switch self {
        case let .importSettings(url, _): "import:\(url.path)"
        case .resetDefaults: "resetDefaults"
        }
    }
}

/// M785 Control の設定・エンジン連携・永続化・診断更新を統括する状態モデル。
@MainActor
final class AppModel: ObservableObject {
    /// 起動時に保存済みの有効状態を自動復元するかどうかの設定。
    @Published private(set) var restoreEnabledOnLaunch: Bool
    /// macOS ログイン項目の登録状態。
    @Published private(set) var loginItemStatus: LoginItemStatus
    /// ログイン項目設定を更新中かどうか。
    @Published private(set) var isUpdatingLoginItem = false

    private let startupPreference: StartupPreference
    private let loginItemService: any LoginItemServicing
    private var savedEnabledAtLaunch = false
    private var launchHandled = false
    private var launchToken: UInt64 = 0

    /// 直近のユーザー操作が意図するセッション状態。
    private enum SessionIntent {
        case stopped
        case diagnostic
        case enabled
    }

    private var lastSessionIntent: SessionIntent = .stopped

    /// アプリ内の現在の表示言語
    @Published private(set) var language: AppLanguage
    /// 表示言語設定の永続化ストア
    private let languagePreference: LanguagePreference
    @Published var settings: AppSettings
    @Published var selectedSection: AppSection = .buttons
    @Published var selectedProfileID: UUID
    @Published var selectedButton: PhysicalButton = .b4
    @Published var diagnostics: DiagnosticsSnapshot = .init()
    @Published var isAccessibilityTrusted: Bool = false
    @Published var isInputMonitoringGranted: Bool = false
    @Published var loadErrorMessage: AppBannerMessage?
    @Published var validationErrorMessage: AppBannerMessage?
    @Published var infoBannerMessage: AppBannerMessage?
    @Published var pendingConfirmation: PendingConfirmation?

    /// 操作の動作テスト用ウィンドウのコントローラを保持する。
    @Published private(set) var actionVerificationController: ActionVerificationWindowController?

    let settingsFileURL: URL

    private let engine: any EngineControlling
    private let radialPanelController: RadialMenuPanelController
    private var pollingTask: Task<Void, Never>?

    /// 操作の動作テスト用ウィンドウを必要に応じて生成し、現在のキーウィンドウを基準に表示する。
    func presentActionVerificationWindow() {
        let controller: ActionVerificationWindowController
        if let existing = actionVerificationController {
            controller = existing
        } else {
            let created = ActionVerificationWindowController(run: { [weak self] button, isTargetReady in
                guard let self else {
                    let message = await MainActor.run {
                        L10n.text("このエンジンは操作テストに対応していません。")
                    }
                    return .refused(message)
                }
                return await self.runActionSelfTest(button: button, isTargetReady: isTargetReady)
            })
            actionVerificationController = created
            controller = created
        }
        controller.show(relativeTo: NSApp.keyWindow)
    }
    
    /// 指定された物理ボタンの操作セルフテストを現在の設定や状態を保持したままエンジンへ委譲して実行する。
    func runActionSelfTest(
        button: PhysicalButton,
        isTargetReady: @escaping @MainActor () -> Bool
    ) async -> ActionSelfTestResult {
        await engine.runActionSelfTest(button: button, isTargetReady: isTargetReady)
    }

    /// 起動時は設定の読込と engine.apply のみ行い、権限要求・自動開始・自動保存は行わない。
    init(engine: any EngineControlling, settingsFileURL: URL? = nil, languageDefaults: UserDefaults = .standard, startupDefaults: UserDefaults = .standard, loginItemService: (any LoginItemServicing)? = nil) {
        let startupPreference = StartupPreference(defaults: startupDefaults)
        let resolvedLoginItemService: any LoginItemServicing = loginItemService ?? SystemLoginItemService()
        self.startupPreference = startupPreference
        self.loginItemService = resolvedLoginItemService
        self.restoreEnabledOnLaunch = startupPreference.load()
        self.loginItemStatus = resolvedLoginItemService.status
        // 保存済みの表示言語を読み込み、後続の初期メッセージ生成前にローカライズ状態へ反映する
        let preference = LanguagePreference(defaults: languageDefaults)
        let initialLanguage = preference.load()
        self.languagePreference = preference
        self.language = initialLanguage
        L10n.setLanguage(initialLanguage)
        self.engine = engine
        self.radialPanelController = RadialMenuPanelController()
        self.settingsFileURL = settingsFileURL ?? Self.resolveSettingsFileURL()

        let defaults = AppSettings.defaults
        self.settings = defaults
        self.selectedProfileID = defaults.profiles.first?.id ?? UUID()

        // 既存設定ファイルが存在する場合のみ読込と検証を試みる（初回起動では自動保存しない）。
        loadSettingsFromDiskIfExists()
        // 起動直後はエンジン停止状態のため、保存せずメモリ上の有効状態のみ停止に揃える。
        self.savedEnabledAtLaunch = self.settings.enabled
        self.settings.enabled = false

        // 放射メニュー起動要求を受け取り、非アクティブパネルを表示する。
        self.engine.onRadialMenuRequest = { [weak self] menuID, screenPoint in
            Task { @MainActor [weak self] in
                self?.presentRadialMenu(id: menuID, at: screenPoint)
            }
        }

        // 起動時は適用のみ。start() や OS 権限要求はユーザーの明示操作まで行わない。
        self.engine.apply(self.settings)
        refreshPermissions()
        refreshDiagnostics()
        startDiagnosticsPolling()
    }

    /// エンジンが実行中（変換有効または読み取り診断中）かどうか。
    var isEngineRunning: Bool {
        diagnostics.state == .running
    }

    /// 読込エラーが未解消で、既存設定ファイル保護中かどうか。
    var hasUnresolvedLoadError: Bool {
        loadErrorMessage != nil
    }

    /// 現在選択中のプロファイル。見つからない場合は先頭プロファイルを返す。
    var selectedProfile: Profile {
        if let found = settings.profiles.first(where: { $0.id == selectedProfileID }) {
            return found
        }
        return settings.profiles.first ?? Profile(name: "すべてのアプリ")
    }

    /// 現在選択中プロファイルの配列インデックス。
    var selectedProfileIndex: Int {
        settings.profiles.firstIndex(where: { $0.id == selectedProfileID }) ?? 0
    }

    /// 直近4秒以内に対象機器で押されたボタンを返す。
    var recentPressedButton: PhysicalButton? {
        guard let button = diagnostics.lastButton, let time = diagnostics.lastButtonTime else {
            return nil
        }
        guard Date().timeIntervalSince(time) <= 4.0 else {
            return nil
        }
        return button
    }

    /// 指定ボタンが直近に押されたボタンかどうかを判定する。
    func isRecentlyPressed(_ button: PhysicalButton) -> Bool {
        recentPressedButton == button
    }

    /// アプリ終了時にポーリング・パネル・エンジンを安全に停止する。
    func shutdown() {
        launchToken &+= 1
        lastSessionIntent = .stopped
        pollingTask?.cancel()
        pollingTask = nil
        radialPanelController.cancelIfOpen()
        actionVerificationController?.invalidate()
        engine.stop()
    }

    /// アプリ内の表示言語を切り替えて保存する（マウス設定やエンジン状態には影響しない）
    func setLanguage(_ value: AppLanguage) {
        guard value != language else { return }
        // 保留中の診断ログを切り替え前の言語で確定させてから言語を更新する
        refreshDiagnostics()
        radialPanelController.cancelIfOpen()
        L10n.setLanguage(value)
        actionVerificationController?.refreshLanguage()
        languagePreference.save(value)
        language = value
    }

    /// 起動時に保存済みの有効状態と設定条件を満たす場合のみ、一度だけ自動でセッション復元を試みる。
    func startAppSessionIfNeeded() async {
        guard !launchHandled else { return }
        launchHandled = true

        guard launchToken == 0,
              restoreEnabledOnLaunch,
              savedEnabledAtLaunch,
              loadErrorMessage == nil else {
            return
        }

        launchToken &+= 1
        let token = launchToken
        settings.enabled = true
        engine.apply(settings)
        await engine.start()
        refreshDiagnostics()

        if launchToken != token {
            switch lastSessionIntent {
            case .enabled:
                return
            case .stopped:
                engine.stop()
                engine.apply(settings)
                refreshDiagnostics()
                return
            case .diagnostic:
                let repairToken = launchToken
                engine.stop()
                settings.enabled = false
                engine.apply(settings)
                await engine.start()
                if launchToken != repairToken {
                    switch lastSessionIntent {
                    case .stopped:
                        engine.stop()
                        engine.apply(settings)
                    case .enabled:
                        engine.apply(settings)
                    case .diagnostic:
                        break
                    }
                }
                refreshDiagnostics()
                return
            }
        }

        switch diagnostics.state {
        case .running, .deviceAbsent:
            return
        default:
            settings.enabled = false
            engine.apply(settings)
            refreshDiagnostics()
        }
    }

    /// 起動時の自動復元設定を専用プリファレンスと公開状態に反映する。
    func setRestoreEnabledOnLaunch(_ value: Bool) {
        startupPreference.save(value)
        restoreEnabledOnLaunch = value
    }

    /// macOS ログイン項目の有効化・無効化を非同期に切り替え、結果状態を更新する。
    func setLaunchAtLogin(_ enabled: Bool) async {
        guard !isUpdatingLoginItem else { return }
        isUpdatingLoginItem = true
        defer {
            isUpdatingLoginItem = false
        }

        do {
            try await loginItemService.setEnabled(enabled)
        } catch {
            validationErrorMessage = .failure(
                prefix: "ログイン時の起動設定を変更できませんでした: {0}",
                error: error as NSError
            )
        }

        refreshLoginItemStatus()
    }

    /// 現在の macOS ログイン項目登録状態をサービスから再取得する。
    func refreshLoginItemStatus() {
        loginItemStatus = loginItemService.status
    }

    /// macOS システム設定のログイン項目画面を開く。
    func openLoginItemSettings() {
        loginItemService.openSettings()
    }

    // MARK: - エンジン制御

    /// 変換の有効/一時停止を切り替える。
    func setEnabled(_ enabled: Bool) async {
        launchToken &+= 1
        lastSessionIntent = enabled ? .enabled : .stopped
        if enabled {
            guard commitEdit({ $0.enabled = true }) else { return }
            await engine.start()
            refreshDiagnostics()
        } else {
            radialPanelController.cancelIfOpen()
            engine.stop()
            settings.enabled = false
            if !commitEdit({ $0.enabled = false }) {
                settings.enabled = false
                engine.apply(settings)
            }
            refreshDiagnostics()
        }
    }

    /// 変換を停止した状態で、診断用の入力確認監視を開始する。
    func startInputCheck() async {
        launchToken &+= 1
        lastSessionIntent = .diagnostic
        radialPanelController.cancelIfOpen()
        engine.stop()
        settings.enabled = false
        guard commitEdit({ $0.enabled = false }) else { return }
        await engine.start()
        refreshDiagnostics()
    }

    /// 診断用の読み取り監視（または動作中エンジン）を停止する。
    func stopInputCheck() {
        launchToken &+= 1
        lastSessionIntent = .stopped
        radialPanelController.cancelIfOpen()
        engine.stop()
        settings.enabled = false
        if !commitEdit({ $0.enabled = false }) {
            settings.enabled = false
            engine.apply(settings)
        }
        refreshDiagnostics()
    }

    /// エンジン診断スナップショットと権限状態を取得して画面へ反映する。
    func refreshDiagnostics() {
        let snapshot = engine.diagnostics()
        diagnostics = snapshot
        radialPanelController.closeIfUnavailable(state: snapshot.state)
    }

    /// OS の権限状態を読み取り専用で確認する（ダイアログは出さない）。
    func refreshPermissions() {
        isAccessibilityTrusted = AXIsProcessTrusted()
        isInputMonitoringGranted = CGPreflightListenEventAccess()
    }

    // MARK: - 設定の検証・保存・読込

    /// 設定候補を SettingsValidator で検証し、成功時のみ反映・保存する。
    @discardableResult
    func commitEdit(_ mutate: (inout AppSettings) -> Void) -> Bool {
        var candidate = settings
        mutate(&candidate)

        do {
            try SettingsValidator.validate(candidate)
        } catch {
            validationErrorMessage = .failure(prefix: "設定の検証に失敗しました: {0}", error: error as NSError)
            return false
        }

        // 読込エラー未解消の間は、既存ファイルを勝手に上書きせずメモリ反映のみ行う。
        if !hasUnresolvedLoadError {
            do {
                try writeSettingsAtomically(candidate, to: settingsFileURL)
            } catch {
                validationErrorMessage = .failure(prefix: "設定ファイルの保存に失敗しました: {0}", error: error as NSError)
                return false
            }
        }

        settings = candidate
        ensureSelectedProfileExists()
        validationErrorMessage = nil
        engine.apply(candidate)
        return true
    }

    /// 既存設定ファイルを手動で再読み込みする。
    func reloadSettingsFromDisk() {
        launchToken &+= 1
        lastSessionIntent = .stopped
        radialPanelController.cancelIfOpen()
        engine.stop()
        loadErrorMessage = nil
        validationErrorMessage = nil
        loadSettingsFromDiskIfExists()
        settings.enabled = false
        engine.apply(settings)
        refreshDiagnostics()
        if loadErrorMessage == nil {
            infoBannerMessage = .message("設定ファイルを再読み込みしました。")
        }
    }

    /// 現在の設定を検証したうえで明示的に設定ファイルへ上書き保存する。
    func saveCurrentSettingsExplicitly() {
        do {
            try SettingsValidator.validate(settings)
            try writeSettingsAtomically(settings, to: settingsFileURL)
            loadErrorMessage = nil
            validationErrorMessage = nil
            infoBannerMessage = .message("現在の設定を保存しました。")
            engine.apply(settings)
        } catch {
            validationErrorMessage = .failure(prefix: "設定を保存できませんでした: {0}", error: error as NSError)
        }
    }

    // MARK: - ボタン・スクロール・ポインター編集

    /// 選択中プロファイルにおける指定ボタンの実効アクションを返す。
    func action(for button: PhysicalButton) -> Action {
        ProfileResolver.resolve(settings: settings, bundleID: selectedProfile.bundleID).buttons[button] ?? .passthrough
    }

    /// 選択中プロファイルの指定ボタンにアクションを設定する（.passthrough も明示上書きとして保存する）。
    func updateAction(_ action: Action, for button: PhysicalButton) {
        let profileID = selectedProfile.id
        _ = commitEdit { draft in
            guard let index = draft.profiles.firstIndex(where: { $0.id == profileID }) else { return }
            draft.profiles[index].buttons[button] = action
        }
    }

    /// 選択中のアプリ固有プロファイルから指定ボタンの上書きを削除し、既定設定を継承させる。
    func inheritAction(for button: PhysicalButton) {
        guard selectedProfile.bundleID != nil else { return }
        let profileID = selectedProfile.id
        _ = commitEdit { draft in
            guard let index = draft.profiles.firstIndex(where: { $0.id == profileID }),
                  draft.profiles[index].bundleID != nil else { return }
            draft.profiles[index].buttons.removeValue(forKey: button)
        }
    }

    /// 選択中プロファイルのスクロール設定を更新する。
    func updateScroll(_ scroll: ScrollSettings) {
        let profileID = selectedProfile.id
        _ = commitEdit { draft in
            guard let index = draft.profiles.firstIndex(where: { $0.id == profileID }) else { return }
            draft.profiles[index].scroll = scroll
        }
    }

    /// 選択中プロファイルのポインター設定を更新する。
    func updatePointer(_ pointer: PointerSettings) {
        let profileID = selectedProfile.id
        _ = commitEdit { draft in
            guard let index = draft.profiles.firstIndex(where: { $0.id == profileID }) else { return }
            draft.profiles[index].pointer = pointer
        }
    }

    /// 指定ボタンの編集画面へ移動する。
    func jumpToButton(_ button: PhysicalButton) {
        selectedButton = button
        selectedSection = .buttons
    }

    // MARK: - プロファイル管理

    /// NSOpenPanel で .app を選び、Bundle ID を読み取ってアプリ別プロファイルを追加する。
    func addProfileFromAppPicker() {
        guard settings.profiles.count < SettingsLimits.maxProfiles else {
            validationErrorMessage = .message("プロファイルは最大 \(SettingsLimits.maxProfiles) 件まで作成できます。")
            return
        }

        let panel = NSOpenPanel()
        panel.title = L10n.text("アプリを選択")
        panel.message = L10n.text("プロファイルを作成するアプリケーション（.app）を選択してください。")
        panel.allowedContentTypes = [.applicationBundle]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false

        guard panel.runModal() == .OK, let appURL = panel.url else { return }
        guard let bundle = Bundle(url: appURL), let bundleID = bundle.bundleIdentifier, !bundleID.isEmpty else {
            validationErrorMessage = .message("選択したアプリから Bundle ID を読み取れませんでした。")
            return
        }

        if let existing = settings.profiles.first(where: { $0.bundleID == bundleID }) {
            selectedProfileID = existing.id
            infoBannerMessage = .message("「\(existing.name)」のプロファイルはすでに存在するため選択しました。")
            return
        }

        let displayName =
            (bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
            ?? (bundle.object(forInfoDictionaryKey: "CFBundleName") as? String)
            ?? FileManager.default.displayName(atPath: appURL.path)

        let newProfile = Profile(name: displayName, bundleID: bundleID)
        if commitEdit({ $0.profiles.append(newProfile) }) {
            selectedProfileID = newProfile.id
            infoBannerMessage = .message("「\(displayName)」のプロファイルを追加しました。")
        }
    }

    /// 指定プロファイルの表示名を変更する。
    func renameProfile(id: UUID, to newName: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            validationErrorMessage = .message("プロファイル名を入力してください。")
            return
        }
        _ = commitEdit { draft in
            guard let index = draft.profiles.firstIndex(where: { $0.id == id }) else { return }
            draft.profiles[index].name = trimmed
        }
    }

    /// アプリ別プロファイルを削除する（グローバルプロファイルは削除不可）。
    func deleteProfile(id: UUID) {
        guard let target = settings.profiles.first(where: { $0.id == id }) else { return }
        guard target.bundleID != nil else {
            validationErrorMessage = .message("グローバル設定（すべてのアプリ）は削除できません。")
            return
        }
        _ = commitEdit { draft in
            draft.profiles.removeAll { $0.id == id }
        }
    }

    // MARK: - 放射メニュー管理

    /// 標準の2項目を持つ新しいアクションメニューを追加する。
    func addRadialMenu() {
        let newMenu = RadialMenu(items: [
            RadialItem(title: "コピー", symbolName: "doc.on.doc", action: .keyCombo(keyCode: 8, modifiers: 1 << 20)),
            RadialItem(title: "貼り付け", symbolName: "doc.on.clipboard", action: .keyCombo(keyCode: 9, modifiers: 1 << 20))
        ])
        _ = commitEdit { draft in
            draft.menus.append(newMenu)
        }
    }

    /// 既存のアクションメニュー内容を検証して更新する。
    func updateRadialMenu(_ menu: RadialMenu) {
        _ = commitEdit { draft in
            guard let index = draft.menus.firstIndex(where: { $0.id == menu.id }) else { return }
            draft.menus[index] = menu
        }
    }

    /// 参照されていないアクションメニューを削除する。
    func deleteRadialMenu(id: RadialMenuID) {
        if isRadialMenuReferenced(id) {
            validationErrorMessage = .message("このアクションメニューはボタンまたはジェスチャーに割り当て中のため削除できません。")
            return
        }
        _ = commitEdit { draft in
            draft.menus.removeAll { $0.id == id }
        }
    }

    /// メニューが空の場合にデフォルトメニューを作成して ID を返す。
    func ensureDefaultRadialMenuID() -> RadialMenuID? {
        if let existing = settings.menus.first?.id {
            return existing
        }
        let created = RadialMenu(items: [
            RadialItem(title: "コピー", symbolName: "doc.on.doc", action: .keyCombo(keyCode: 8, modifiers: 1 << 20)),
            RadialItem(title: "貼り付け", symbolName: "doc.on.clipboard", action: .keyCombo(keyCode: 9, modifiers: 1 << 20))
        ])
        if commitEdit({ $0.menus.append(created) }) {
            return created.id
        }
        return nil
    }

    // MARK: - インポート / エクスポート / 初期化

    /// JSON ファイルを選択し、検証通過後に確認ダイアログを表示する。
    func beginImportSettings() {
        let panel = NSOpenPanel()
        panel.title = L10n.text("設定 JSON を読み込む")
        panel.allowedContentTypes = [.json]
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false

        guard panel.runModal() == .OK, let url = panel.url else { return }

        do {
            let data = try Data(contentsOf: url)
            let decoded = try JSONDecoder().decode(AppSettings.self, from: data)
            try SettingsValidator.validate(decoded)
            pendingConfirmation = .importSettings(url: url, settings: decoded)
        } catch {
            validationErrorMessage = .failure(prefix: "インポート対象の JSON を読み込めませんでした: {0}", error: error as NSError)
        }
    }

    /// 現在の設定を検証してから JSON ファイルへ書き出す。
    func exportSettings() {
        do {
            try SettingsValidator.validate(settings)
        } catch {
            validationErrorMessage = .failure(prefix: "現在の設定に検証エラーがあるため書き出せません: {0}", error: error as NSError)
            return
        }

        let panel = NSSavePanel()
        panel.title = L10n.text("設定を JSON として書き出す")
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "m785-settings.json"

        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try writeSettingsAtomically(settings, to: url)
            infoBannerMessage = .message("設定を書き出しました: \(url.lastPathComponent)")
        } catch {
            validationErrorMessage = .failure(prefix: "書き出しに失敗しました: {0}", error: error as NSError)
        }
    }

    /// 初期設定へ戻す確認ダイアログを開く。
    func requestResetDefaults() {
        pendingConfirmation = .resetDefaults
    }

    /// 確認ダイアログでユーザーが承認した操作（インポートまたは初期化）を実行する。
    func confirmPendingAction() {
        launchToken &+= 1
        lastSessionIntent = .stopped
        guard let pending = pendingConfirmation else { return }
        pendingConfirmation = nil

        switch pending {
        case let .importSettings(_, imported):
            applyValidatedReplacement(imported, successMessage: "設定をインポートして保存しました。")
        case .resetDefaults:
            applyValidatedReplacement(AppSettings.defaults, successMessage: "初期設定へ戻しました（変換は無効です）。")
        }
    }

    /// 確認ダイアログをキャンセルする。
    func cancelPendingAction() {
        pendingConfirmation = nil
    }

    // MARK: - 権限要求・システム設定起動

    /// ボタン押下時のみ OS のアクセシビリティ権限説明ダイアログを要求する。
    func requestAccessibilityPermission() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        refreshPermissions()
    }

    /// ボタン押下時のみ OS の入力監視権限を要求する。
    func requestInputMonitoringPermission() {
        _ = CGRequestListenEventAccess()
        refreshPermissions()
    }

    /// システム設定のアクセシビリティ項目を開く。
    func openAccessibilitySystemSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") else {
            return
        }
        _ = NSWorkspace.shared.open(url)
    }

    /// システム設定の入力監視項目を開く。
    func openInputMonitoringSystemSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent") else {
            return
        }
        _ = NSWorkspace.shared.open(url)
    }

    /// 検証エラーバナーを閉じる。
    func dismissValidationError() {
        validationErrorMessage = nil
    }

    /// 情報バナーを閉じる。
    func dismissInfoBanner() {
        infoBannerMessage = nil
    }

    // MARK: - 内部処理

    /// 0.5秒ごとに診断情報と権限状態（読み取り専用）を更新する。
    private func startDiagnosticsPolling() {
        pollingTask?.cancel()
        pollingTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))
                guard !Task.isCancelled, let self else { break }
                self.refreshDiagnostics()
                self.refreshPermissions()
            }
        }
    }

    /// 放射メニューパネルを表示し、選択または取消結果をエンジンへ返す。
    private func presentRadialMenu(id: RadialMenuID, at screenPoint: CGPoint) {
        guard let menu = settings.menus.first(where: { $0.id == id }) else {
            engine.radialMenuDidSelect(nil)
            return
        }
        guard diagnostics.state == .running else {
            engine.radialMenuDidSelect(nil)
            return
        }
        radialPanelController.present(
            menu: menu,
            near: screenPoint,
            stateProvider: { [weak self] in
                self?.engine.diagnostics().state ?? .stopped
            },
            onComplete: { [weak self] selectedItem in
                self?.engine.radialMenuDidSelect(selectedItem)
            }
        )
    }

    /// 既存設定ファイルが存在する場合のみ読み込み、失敗してもファイルを上書きしない。
    private func loadSettingsFromDiskIfExists() {
        guard FileManager.default.fileExists(atPath: settingsFileURL.path) else {
            // 初回起動時はデフォルト設定のまま保持し、自動保存はしない。
            return
        }

        do {
            let data = try Data(contentsOf: settingsFileURL)
            let decoded = try JSONDecoder().decode(AppSettings.self, from: data)
            let migrated = PointerRangeMigration.loadedSettings(decoded)
            try SettingsValidator.validate(migrated)
            settings = migrated
            ensureSelectedProfileExists()
            loadErrorMessage = nil
        } catch {
            // 読込失敗時は既存ファイルを保護するため書き換えず、理由を画面へ表示する。
            loadErrorMessage = .failure(prefix: "設定ファイルの読み込みまたは検証に失敗したため、既存のファイルは変更せず初期設定で起動しました。理由: {0}", error: error as NSError)
        }
    }

    /// 検証済み設定で現在の設定を置換し、原子的保存とエンジン反映を行う。
    private func applyValidatedReplacement(_ replacement: AppSettings, successMessage: L10nMessage) {
        var safeReplacement = replacement
        safeReplacement.enabled = false
        do {
            try SettingsValidator.validate(safeReplacement)
            try writeSettingsAtomically(safeReplacement, to: settingsFileURL)
            radialPanelController.cancelIfOpen()
            engine.stop()
            settings = safeReplacement
            ensureSelectedProfileExists()
            loadErrorMessage = nil
            validationErrorMessage = nil
            infoBannerMessage = .message(successMessage)
            engine.apply(safeReplacement)
            refreshDiagnostics()
        } catch {
            validationErrorMessage = .failure(prefix: "設定の反映に失敗しました: {0}", error: error as NSError)
        }
    }

    /// JSON を親ディレクトリ作成のうえ原子的に書き込む。
    private func writeSettingsAtomically(_ value: AppSettings, to url: URL) throws {
        let directory = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(value)
        try data.write(to: url, options: .atomic)
    }

    /// 選択中プロファイル ID が存在しない場合に先頭プロファイルへ戻す。
    private func ensureSelectedProfileExists() {
        if !settings.profiles.contains(where: { $0.id == selectedProfileID }),
           let first = settings.profiles.first {
            selectedProfileID = first.id
        }
    }

    /// 指定の放射メニュー ID がボタンやジェスチャーから参照されているかを確認する。
    private func isRadialMenuReferenced(_ id: RadialMenuID) -> Bool {
        func containsReference(_ action: Action) -> Bool {
            switch action {
            case let .radialMenu(menuID):
                return menuID == id
            case let .gesture(binding):
                return binding.actions.values.contains(where: containsReference)
            case let .sequence(steps):
                return steps.contains { containsReference($0.action) }
            case .passthrough, .none, .keyCombo, .mouseButton, .systemAction, .launchApp:
                return false
            }
        }

        return settings.profiles.contains { profile in
            profile.buttons.values.contains(where: containsReference)
        }
    }

    /// --config-dir 引数または標準 Application Support 配下の設定ファイルパスを解決する。
    private static func resolveSettingsFileURL() -> URL {
        let args = CommandLine.arguments
        for index in args.indices {
            let arg = args[index]
            if arg == "--config-dir", index + 1 < args.count {
                let customDir = URL(fileURLWithPath: args[index + 1], isDirectory: true)
                return customDir.appendingPathComponent("settings.json")
            }
            if arg.hasPrefix("--config-dir=") {
                let path = String(arg.dropFirst("--config-dir=".count))
                if !path.isEmpty {
                    let customDir = URL(fileURLWithPath: path, isDirectory: true)
                    return customDir.appendingPathComponent("settings.json")
                }
            }
        }

        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support", isDirectory: true)
        return appSupport
            .appendingPathComponent("M785Control", isDirectory: true)
            .appendingPathComponent("settings.json")
    }
}
