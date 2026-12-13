import AppKit
import Combine
import M785Core

/// 設定済みアクションのOS受信を確認する動作テストウィンドウのコントローラ。
@MainActor
internal final class ActionVerificationWindowController: NSWindowController, NSWindowDelegate, ObservableObject {
    @Published var summary: String = ""
    @Published var log: [String] = []

    let runAction: @MainActor (PhysicalButton, @escaping @MainActor () -> Bool) async -> ActionSelfTestResult
    var currentButton: PhysicalButton?
    var busy: Bool = false
    var page: String = "B"
    var sawBack: Bool = false
    var sawClose: Bool = false
    var confirmedClose: Bool = false
    var monitor: Any?
    var testTask: Task<Void, Never>?

    let pageLabel = NSTextField(labelWithString: "")
    let statusLabel = NSTextField(wrappingLabelWithString: "")
    let logLabel = NSTextField(wrappingLabelWithString: "")
    let logScrollView = NSScrollView()
    var actionButtons: [NSButton] = []

    /// 動作テスト用ウィンドウを生成し、所有者・デリゲート・UIを初期化する。
    init(run: @escaping @MainActor (PhysicalButton, @escaping @MainActor () -> Bool) async -> ActionSelfTestResult) {
        self.runAction = run
        let window = ActionVerificationWindow(
            contentRect: NSRect(x: 0, y: 0, width: 680, height: 520),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = L10n.text("操作の動作テスト")
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.owner = self
        window.delegate = self
        logScrollView.translatesAutoresizingMaskIntoConstraints = false
        logScrollView.heightAnchor.constraint(equalToConstant: 160).isActive = true
        buildUI()
    }

    required init?(coder: NSCoder) {
        return nil
    }

    /// 親ウィンドウと同一モニターの可視領域へ収めて配置し、自己Appがアクティブ時のみ前面表示する。
    func show(relativeTo parent: NSWindow?) {
        guard let window, let screen = parent?.screen ?? NSApp?.mainWindow?.screen else { return }
        let visible = screen.visibleFrame
        let anchor = parent?.frame ?? NSApp?.mainWindow?.frame ?? visible
        let size = window.frame.size
        let maxX = max(visible.minX, visible.maxX - size.width)
        let maxY = max(visible.minY, visible.maxY - size.height)
        let origin = NSPoint(
            x: min(max(anchor.midX - size.width / 2, visible.minX), maxX),
            y: min(max(anchor.midY - size.height / 2, visible.minY), maxY)
        )
        window.setFrameOrigin(origin)
        installMonitor()
        if NSApp?.isActive == true {
            window.makeKeyAndOrderFront(nil)
        }
    }

    /// 表示言語の切り替えに応じてタイトルとUI文言を再構築する（過去ログは変更しない）。
    func refreshLanguage() {
        window?.title = L10n.text("操作の動作テスト")
        buildUI()
    }

    /// AppKitのみで構成された動作テスト画面のレイアウトを構築する。
    func buildUI() {
        guard let contentView = window?.contentView else { return }
        contentView.subviews.forEach { $0.removeFromSuperview() }
        [pageLabel, statusLabel, logLabel, logScrollView].forEach { $0.removeFromSuperview() }

        let desc1 = NSTextField(wrappingLabelWithString: L10n.text("物理ボタンを押さずに、設定した操作のOS受信を確認します。"))
        let desc2 = NSTextField(wrappingLabelWithString: L10n.text("このテストはマウス本体の入力を検証しません。"))
        desc2.textColor = .secondaryLabelColor

        pageLabel.font = .boldSystemFont(ofSize: 15)
        let pageBButton = NSButton(title: L10n.text("ページBへ"), target: self, action: #selector(pageB))

        let btn3 = NSButton(title: L10n.text(.init(key: "ボタン{0}の操作をテスト", args: ["3"])), target: self, action: #selector(test3))
        let btn4 = NSButton(title: L10n.text(.init(key: "ボタン{0}の操作をテスト", args: ["4"])), target: self, action: #selector(test4))
        let btn5 = NSButton(title: L10n.text(.init(key: "ボタン{0}の操作をテスト", args: ["5"])), target: self, action: #selector(test5))
        actionButtons = [btn3, btn4, btn5]
        actionButtons.forEach { $0.isEnabled = !busy }

        let buttonRow = NSStackView(views: actionButtons)
        buttonRow.orientation = .horizontal
        buttonRow.alignment = .centerY
        buttonRow.spacing = 12

        statusLabel.font = .systemFont(ofSize: 13, weight: .medium)
        statusLabel.stringValue = summary
        logLabel.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        logLabel.stringValue = log.joined(separator: "\n")
        logLabel.translatesAutoresizingMaskIntoConstraints = true

        logScrollView.hasVerticalScroller = true
        logScrollView.hasHorizontalScroller = false
        logScrollView.autohidesScrollers = true
        logScrollView.borderType = .bezelBorder
        logScrollView.drawsBackground = false
        logScrollView.documentView = logLabel

        let stack = NSStackView(views: [desc1, desc2, pageLabel, pageBButton, buttonRow, statusLabel, logScrollView])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 20),
            stack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -20),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: contentView.bottomAnchor, constant: -20),
            desc1.widthAnchor.constraint(equalTo: stack.widthAnchor),
            desc2.widthAnchor.constraint(equalTo: stack.widthAnchor),
            statusLabel.widthAnchor.constraint(equalTo: stack.widthAnchor),
            logScrollView.widthAnchor.constraint(equalTo: stack.widthAnchor),
        ])
        contentView.layoutSubtreeIfNeeded()
        updateLogLayout()
        updatePage()
    }

    /// ログを最大20件まで追記し、要約・ステータス・ログ表示を更新する。
    func appendLog(_ text: String) {
        log.append(text)
        if log.count > 20 {
            log.removeFirst(log.count - 20)
        }
        summary = text
        statusLabel.stringValue = summary
        logLabel.stringValue = log.joined(separator: "\n")
        updateLogLayout()
    }

    /// ログ表示領域の幅と高さを最新内容に合わせて更新し、末尾の最新行へスクロールする。
    func updateLogLayout() {
        let fallbackWidth = max((window?.contentView?.bounds.width ?? 680) - 40, 200)
        let contentSize = logScrollView.contentSize
        let width = contentSize.width > 1 ? contentSize.width : fallbackWidth
        logLabel.preferredMaxLayoutWidth = width
        logLabel.frame.size.width = width
        let height = max(logLabel.fittingSize.height, contentSize.height)
        logLabel.frame = NSRect(x: 0, y: 0, width: width, height: height)
        let bottomY = logLabel.isFlipped ? max(0, height - contentSize.height) : 0
        logScrollView.contentView.scroll(to: NSPoint(x: 0, y: bottomY))
        logScrollView.reflectScrolledClipView(logScrollView.contentView)
    }

    /// 現在の検証ページ表示を更新する。
    func updatePage() {
        pageLabel.stringValue = L10n.text(.init(key: "検証ページ {0}", args: [page]))
    }

    /// ホイール（b3）の操作テストを開始する。
    @objc func test3() { runTest(.b3) }

    /// 戻る（b4）の操作テストを開始する。
    @objc func test4() { runTest(.b4) }

    /// 閉じる（b5）の操作テストを開始する。
    @objc func test5() { runTest(.b5) }

    /// 検証ページをページBへ戻して表示を更新する。
    @objc func pageB() {
        page = "B"
        updatePage()
    }
}
