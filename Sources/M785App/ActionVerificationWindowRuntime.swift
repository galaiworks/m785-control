import AppKit
import Combine
import M785Core

/// 動作自己確認ウィンドウのイベント監視・ショートカット受信・テスト制御拡張。
extension ActionVerificationWindowController {
    private static let syntheticMarker: Int64 = 0x4d373835434f4e54

    /// 描画やボタン番号から独立し、実行された操作と照合する効果だけを表す。
    private enum VerificationEffect {
        case back, close, visual, unsupported
    }

    /// backendの実行結果を、専用窓で検証できる効果へ分類する。
    private func verificationEffect(for action: Action) -> VerificationEffect {
        switch action {
        case .systemAction(.back): return .back
        case .systemAction(.missionControl), .systemAction(.appExpose): return .visual
        case let .keyCombo(code, modifiers) where modifiers == 1 << 20:
            switch code {
            case 33: return .back
            case 13: return .close
            default: return .unsupported
            }
        default: return .unsupported
        }
    }

    /// ローカルイベント監視を開始し、合成キーイベントのみを観測する。
    func installMonitor() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp, .flagsChanged]) { [weak self] event in
            MainActor.assumeIsolated { self?.observe(event) }
            return event
        }
    }

    /// 監視を解除し、進行中の自己確認タスクをキャンセルする。
    func invalidate() {
        removeMonitor()
        testTask?.cancel()
        testTask = nil
    }

    /// 指定ボタンの自己確認を実行し、送信およびOS受信確認の結果を表示する。
    func runTest(_ button: PhysicalButton) {
        guard !busy else { return }
        installMonitor()
        currentButton = button
        sawBack = false
        sawClose = false
        confirmedClose = false
        page = "B"
        updatePage()
        busy = true
        actionButtons.forEach { $0.isEnabled = false }

        let ready: @MainActor () -> Bool = { [weak self] in
            guard let self, let window = self.window else { return false }
            let frontPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
            return window.isKeyWindow && NSApplication.shared.isActive && frontPID == ProcessInfo.processInfo.processIdentifier
        }

        testTask?.cancel()
        testTask = Task { [weak self] in
            guard let self else { return }
            defer {
                self.busy = false
                self.actionButtons.forEach { $0.isEnabled = true }
                self.currentButton = nil
                if self.window?.isVisible != true { self.removeMonitor() }
                self.testTask = nil
            }
            let result = await self.runAction(button, ready)
            await self.handleResult(result)
        }
    }

    /// 合成コマンドショートカット（戻る:33 / 閉じる:13）だけを処理する。
    func handleEquivalent(_ event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
        guard isSynthetic(event), event.type == .keyDown, modifiers == .command else {
            return false
        }
        switch event.keyCode {
        case 33 where event.charactersIgnoringModifiers == "[":
            sawBack = true
            page = "A"
            updatePage()
            appendLog(L10n.text("戻る操作を受信しました。"))
            return true
        case 13 where event.charactersIgnoringModifiers?.lowercased() == "w":
            sawClose = true
            appendLog(L10n.text("閉じる操作を受信しました。"))
            window?.performClose(nil)
            return true
        default:
            return false
        }
    }

    /// テスト実行中の合成イベントのみを観測し、通常入力は読まずに無視する。
    func observe(_ event: NSEvent) {
        guard currentButton != nil, isSynthetic(event) else { return }
        let code = event.keyCode
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let phase = event.type == .keyDown ? "down" : (event.type == .keyUp ? "up" : "flags")
        let chars = (event.type == .keyDown || event.type == .keyUp) ? (event.charactersIgnoringModifiers ?? "") : "-"
        let flagsText = String(format: "0x%lx", flags.rawValue)
        let line = L10n.text(.init(
            key: "合成イベント: phase={0} code={1} chars={2} flags={3}",
            args: [phase, String(code), chars, flagsText]
        ))
        appendLog(line)
        if event.type == .keyDown, flags.contains(.command) {
            if code == 33 { sawBack = true }
            if code == 13 { sawClose = true }
        }
    }

    /// 任意の試験ボタンの厳密な合成閉鎖を記録し、合格には結果Actionとの一致も要求する。
    @objc func windowWillClose(_ notification: Notification) {
        guard let closed = notification.object as? NSWindow, closed === window else { return }
        if currentButton != nil,
           let closeEvent = NSApp?.currentEvent,
           isSyntheticCloseEvent(closeEvent),
           closeEvent.modifierFlags.intersection([.command, .control, .option, .shift]) == .command,
           closeEvent.charactersIgnoringModifiers?.lowercased() == "w" {
            confirmedClose = true
            appendLog(L10n.text("自己確認ウィンドウの閉鎖を確認しました。"))
        } else {
            appendLog(L10n.text("ウィンドウが手動で閉じられました。"))
        }
        if !busy { removeMonitor() }
    }

    /// 自己確認の結果を反映し、必要に応じて最大2秒待機して受信確認を行う。
    private func handleResult(_ result: ActionSelfTestResult) async {
        switch result {
        case .executed(let action, _, let posted, let failed):
            guard failed == 0 else {
                recordSummary(L10n.text(.init(
                    key: "自己確認の送信要求が失敗しました（送信 {0}件 / 失敗 {1}件）。",
                    args: [String(posted), String(failed)]
                )))
                return
            }
            recordSummary(L10n.text(.init(
                key: "送信要求 {0}件。OSの受信を確認中です。",
                args: [String(posted)]
            )))
            let effect = verificationEffect(for: action)
            switch effect {
            case .visual:
                recordSummary(L10n.text("ウィンドウ一覧の表示を確認してください。"))
                return
            case .unsupported:
                recordSummary(L10n.text(.init(
                    key: "自己確認に未対応のアクションです: {0}", args: [action.title]
                )))
                return
            case .back, .close: break
            }
            for _ in 0..<20 {
                if isReceived(for: effect) || Task.isCancelled { break }
                try? await Task.sleep(for: .milliseconds(100))
            }
            guard !Task.isCancelled else { return }
            switch effect {
            case .back:
                recordSummary(isReceived(for: .back) ? L10n.text("自己確認ウィンドウで戻る操作の受信を確認しました。") : L10n.text("戻る操作の受信を確認できませんでした（未受信）。"))
            case .close:
                recordSummary(isReceived(for: .close) ? L10n.text("自己確認ウィンドウで閉じる操作の受信を確認しました。") : L10n.text("閉じる操作の受信を確認できませんでした（未受信）。"))
            case .visual, .unsupported: break
            }
        case .refused(let reason):
            recordSummary(L10n.text(.init(
                key: "自己確認は拒否されました: {0}",
                args: [L10n.text(.init(key: reason))]
            )))
        case .unsupported(let action):
            recordSummary(L10n.text(.init(
                key: "自己確認に未対応のアクションです: {0}",
                args: [action.title]
            )))
        case .cancelled:
            recordSummary(L10n.text("自己確認はキャンセルされました。"))
        case .releaseFailed(let keyCodes):
            recordSummary(L10n.text(.init(
                key: "キー解放に失敗しました（キーコード: {0}）。",
                args: [keyCodes.map(String.init).joined(separator: ", ")]
            )))
        }
    }

    /// 実行された操作のOS受信と、対応する画面状態の変化を照合する。
    private func isReceived(for effect: VerificationEffect) -> Bool {
        switch effect {
        case .back: return sawBack && page == "A"
        case .close: return sawClose && confirmedClose && (window?.isVisible == false)
        case .visual, .unsupported: return false
        }
    }

    /// 現在のイベントが自作マーカー付きのCmd+W（keyDown）であるかを判定する。
    private func isSyntheticCloseEvent(_ event: NSEvent?) -> Bool {
        guard let event, isSynthetic(event), event.type == .keyDown else {
            return false
        }
        return event.modifierFlags.contains(.command) && event.keyCode == 13
    }

    /// イベントが自己確認用に送信した自作マーカー付き合成イベントかを判定する。
    private func isSynthetic(_ event: NSEvent) -> Bool {
        event.cgEvent?.getIntegerValueField(.eventSourceUserData) == Self.syntheticMarker
    }

    private func removeMonitor() {
        guard let monitor else { return }
        NSEvent.removeMonitor(monitor)
        self.monitor = nil
    }

    private func recordSummary(_ text: String) {
        summary = text
        statusLabel.stringValue = text
        appendLog(text)
    }
}

/// 合成ショートカットのみコントローラへ委譲する自己確認用ウィンドウ。
@MainActor
final class ActionVerificationWindow: NSWindow {
    weak var owner: ActionVerificationWindowController?

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if let owner, owner.handleEquivalent(event) { return true }
        return super.performKeyEquivalent(with: event)
    }
}
