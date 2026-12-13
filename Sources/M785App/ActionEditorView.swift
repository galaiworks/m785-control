import AppKit
import M785Core
import SwiftUI
import UniformTypeIdentifiers

/// アクション編集がどの階層・用途で行われているかを表し、不正な入れ子を UI レベルで防止する。
enum ActionEditContext: Equatable {
    case topLevel
    case sequenceStep(depth: Int)
    case gestureDirection
    case radialItem
}

/// UI のアクション種別ピッカー用列挙型。
enum ActionKind: String, CaseIterable, Identifiable {
    case passthrough
    case none
    case keyCombo
    case mouseButton
    case systemAction
    case launchApp
    case sequence
    case gesture
    case radialMenu

    var id: String { rawValue }

    var title: String {
        switch self {
        case .passthrough: L10n.text("通常の動作")
        case .none: L10n.text("何もしない")
        case .keyCombo: L10n.text("ショートカット")
        case .mouseButton: L10n.text("マウスボタン")
        case .systemAction: L10n.text("システム操作")
        case .launchApp: L10n.text("アプリ起動")
        case .sequence: L10n.text("複数の操作（シーケンス）")
        case .gesture: L10n.text("押しながら動かす（ジェスチャー）")
        case .radialMenu: L10n.text("アクションメニュー（放射メニュー）")
        }
    }

    /// 各アクション種類の意味と使用例を日本語で返す。
    var helpText: String {
        switch self {
        case .passthrough:
            return L10n.text("ボタン本来の標準動作をそのまま通します。例：進む・戻るや中クリックを既定のまま使う。")
        case .none:
            return L10n.text("このボタンを押しても何も実行しません。例：誤操作しやすいボタンを無効化する。")
        case .keyCombo:
            return L10n.text("指定した修飾キーとキーの組み合わせを送信します。例：⌘+Cでコピー、⌘+Shift+4で画面撮影。")
        case .mouseButton:
            return L10n.text("別のマウスボタン入力として動作させます。例：サイドボタンに中クリックや右クリックを割り当てる。")
        case .systemAction:
            return L10n.text("Mission Controlや音量調整などmacOSのシステム機能を実行します。例：デスクトップ表示やミュート切替。")
        case .launchApp:
            return L10n.text("指定したアプリを起動または最前面に切り替えます。例：ブラウザやメモアプリを一押しで開く。")
        case .sequence:
            return L10n.text("複数のキー入力や待機を最大16操作まで順番に自動実行します。例：全選択→コピー→別タブへ移動を連続実行する。")
        case .gesture:
            return L10n.text("ボタンを押しながらマウスを上下左右に動かして別々の操作を呼び出します。例：上でMission Control、左右でスペース切替。")
        case .radialMenu:
            return L10n.text("カーソル位置に円形メニューを開き、項目クリックで操作を実行します。外側クリックやEscキーで取り消せます。")
        }
    }

    /// 文脈ごとに許可されるアクション種別だけを返す（SettingsValidator 制約と整合）。
    static func allowedKinds(for context: ActionEditContext) -> [ActionKind] {
        switch context {
        case .topLevel:
            return Self.allCases
        case let .sequenceStep(depth):
            // sequence 内には gesture と radialMenu を置かない。sequence の入れ子は深さ4まで。
            var kinds: [ActionKind] = [.passthrough, .none, .keyCombo, .mouseButton, .systemAction, .launchApp]
            if depth < SettingsLimits.maxNestingDepth {
                kinds.append(.sequence)
            }
            return kinds
        case .gestureDirection:
            // ジェスチャー方向にはショートカット/システム/マウスボタン/アプリ起動/メニュー等を設定可能（入れ子ジェスチャー不可）。
            return [.passthrough, .none, .keyCombo, .mouseButton, .systemAction, .launchApp, .radialMenu]
        case .radialItem:
            // 放射メニュー項目には gesture と radialMenu を置かない。
            return [.passthrough, .none, .keyCombo, .mouseButton, .systemAction, .launchApp, .sequence]
        }
    }

    /// 既存 Action から対応する種別を返す。
    static func kind(of action: Action) -> ActionKind {
        switch action {
        case .passthrough: .passthrough
        case .none: .none
        case .keyCombo: .keyCombo
        case .mouseButton: .mouseButton
        case .systemAction: .systemAction
        case .launchApp: .launchApp
        case .sequence: .sequence
        case .gesture: .gesture
        case .radialMenu: .radialMenu
        }
    }
}

/// アクション種類の説明をツールチップとポップオーバーで表示するヘルプボタン。
struct ActionHelpButton: View {
    let kind: ActionKind
    let kinds: [ActionKind]

    @State private var show = false

    var body: some View {
        Button {
            show = true
        } label: {
            Image(systemName: "questionmark.circle")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L10n.text("アクション種類のヘルプ"))
        .help(kind.helpText)
        .onHover { hovering in
            if hovering {
                show = true
            }
        }
        .popover(isPresented: $show, arrowEdge: .bottom) {
            guideContent
        }
    }

    /// 選択可能な全アクション種類の説明一覧をスクロール表示する。
    private var guideContent: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.text("アクション種類ガイド"))
                .font(.headline)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(kinds, id: \.self) { item in
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(item.title)
                                    .font(.subheadline.weight(.semibold))
                                if item == kind {
                                    Text(L10n.text("選択中"))
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Text(item.helpText)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(.vertical, 2)
            }
            .frame(maxHeight: 340)
        }
        .padding(12)
        .frame(width: 380)
        .frame(maxHeight: 400)
    }
}

/// 任意の Action を文脈制約つきで編集する共通エディタ。
struct ActionEditorView: View {
    let action: Action
    let context: ActionEditContext
    let availableMenus: [RadialMenu]
    let onCreateDefaultMenu: () -> RadialMenuID?
    let onChange: (Action) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                Text(L10n.text("アクション種類"))
                    .font(.subheadline.weight(.medium))
                ActionHelpButton(kind: ActionKind.kind(of: action), kinds: allowedKinds)
                Spacer()
                Picker(L10n.text("アクション種類"), selection: kindBinding) {
                    ForEach(allowedKinds, id: \.self) { kind in
                        Text(kind.title + "  ？")
                            .help(kind.helpText)
                            .tag(kind)
                    }
                }
                .labelsHidden()
                .frame(maxWidth: 260)
            }

            actionDetailView
        }
    }

    private var allowedKinds: [ActionKind] {
        let base = ActionKind.allowedKinds(for: context)
        let current = ActionKind.kind(of: action)
        return base.contains(current) ? base : [current] + base
    }

    private var kindBinding: Binding<ActionKind> {
        Binding(
            get: { ActionKind.kind(of: action) },
            set: { newKind in
                guard newKind != ActionKind.kind(of: action) else { return }
                onChange(defaultAction(for: newKind))
            }
        )
    }

    @ViewBuilder
    private var actionDetailView: some View {
        switch action {
        case .passthrough:
            Text(L10n.text("マウス本来の標準動作をそのまま実行します。"))
                .font(.caption)
                .foregroundStyle(.secondary)
        case .none:
            Text(L10n.text("このボタン入力を無効化します。"))
                .font(.caption)
                .foregroundStyle(.secondary)
        case let .keyCombo(keyCode, modifiers):
            ShortcutRecorderView(keyCode: keyCode, modifiers: modifiers) { code, flags in
                onChange(.keyCombo(keyCode: code, modifiers: flags))
            }
        case let .mouseButton(index):
            MouseButtonPickerView(selectedIndex: index) { newIndex in
                onChange(.mouseButton(newIndex))
            }
        case let .systemAction(systemAction):
            SystemActionPickerView(selected: systemAction) { newSystem in
                onChange(.systemAction(newSystem))
            }
        case let .launchApp(path):
            AppLaunchPickerView(appPath: path) { newPath in
                onChange(.launchApp(path: newPath))
            }
        case let .sequence(steps):
            SequenceEditorView(
                steps: steps,
                nextDepth: nextSequenceDepth,
                onChange: { updatedSteps in
                    onChange(.sequence(updatedSteps))
                }
            )
        case let .gesture(binding):
            GestureEditorView(
                binding: binding,
                availableMenus: availableMenus,
                onCreateDefaultMenu: onCreateDefaultMenu,
                onChange: { updatedBinding in
                    onChange(.gesture(updatedBinding))
                }
            )
        case let .radialMenu(menuID):
            RadialMenuSelectionView(
                selectedMenuID: menuID,
                availableMenus: availableMenus,
                onCreateDefaultMenu: onCreateDefaultMenu,
                onSelect: { newID in
                    onChange(.radialMenu(newID))
                }
            )
        }
    }

    private var nextSequenceDepth: Int {
        switch context {
        case .topLevel: 1
        case let .sequenceStep(depth): depth + 1
        case .gestureDirection: 1
        case .radialItem: 1
        }
    }

    /// 種類切替時に検証へ通る安全な初期 Action を生成する。
    private func defaultAction(for kind: ActionKind) -> Action {
        switch kind {
        case .passthrough:
            return .passthrough
        case .none:
            return .none
        case .keyCombo:
            return .keyCombo(keyCode: 8, modifiers: 1 << 20)
        case .mouseButton:
            return .mouseButton(0)
        case .systemAction:
            return .systemAction(.missionControl)
        case .launchApp:
            return .launchApp(path: "/System/Applications/Calculator.app")
        case .sequence:
            return .sequence([Step(action: .systemAction(.missionControl), delayMs: 0)])
        case .gesture:
            return .gesture(GestureBinding(thresholdPx: 45, actions: [.tap: .passthrough]))
        case .radialMenu:
            if let menuID = availableMenus.first?.id ?? onCreateDefaultMenu() {
                return .radialMenu(menuID)
            }
            return .passthrough
        }
    }
}

/// 設定画面で「記録中」の間だけローカル NSEvent を受け取り、キーコードと修飾キーのみを記録するコントローラ。
@MainActor
final class ShortcutRecorderController: ObservableObject {
    @Published var isRecording: Bool = false

    private var eventMonitor: Any?
    private var resignActiveObserver: NSObjectProtocol?
    private var resignKeyObserver: NSObjectProtocol?
    private weak var recordingWindow: NSWindow?
    private var onRecord: ((UInt16, UInt64) -> Void)?

    /// 明示的なクリックでショートカット記録を開始する。
    func startRecording(onRecord: @escaping (UInt16, UInt64) -> Void) {
        stopRecording()

        let app = NSApplication.shared
        // モーダル表示中やキーウィンドウ不在時は記録を開始しない。
        guard app.modalWindow == nil, let targetWindow = app.keyWindow else {
            return
        }

        self.recordingWindow = targetWindow
        self.onRecord = onRecord
        isRecording = true

        // アプリが非アクティブになったら即座に記録を終了する。
        resignActiveObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.stopRecording()
            }
        }

        // 記録元ウィンドウがキーフォーカスを失ったら即座に記録を終了する。
        resignKeyObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification,
            object: targetWindow,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.stopRecording()
            }
        }

        // キー押下とマウスクリックのみ一時監視し、通常の文字入力履歴は保持しない。
        let eventMask: NSEvent.EventTypeMask = [
            .keyDown,
            .leftMouseDown,
            .rightMouseDown,
            .otherMouseDown
        ]
        eventMonitor = NSEvent.addLocalMonitorForEvents(matching: eventMask) { [weak self] event in
            switch event.type {
            case .leftMouseDown, .rightMouseDown, .otherMouseDown:
                // マウスイベントでは keyCode を参照せず、記録を停止してクリックを透過する。
                MainActor.assumeIsolated {
                    self?.stopRecording()
                }
                return event
            case .keyDown:
                let code = event.keyCode
                let flags = event.modifierFlags
                let windowNumber = event.windowNumber
                let consumed = MainActor.assumeIsolated {
                    self?.handleKeyDown(
                        keyCode: code,
                        modifierFlags: flags,
                        windowNumber: windowNumber
                    ) ?? false
                }
                return consumed ? nil : event
            default:
                return event
            }
        }
    }

    /// 記録を終了してイベント監視と通知オブザーバを確実に解除する。
    func stopRecording() {
        if let monitor = eventMonitor {
            NSEvent.removeMonitor(monitor)
            eventMonitor = nil
        }
        if let observer = resignActiveObserver {
            NotificationCenter.default.removeObserver(observer)
            resignActiveObserver = nil
        }
        if let observer = resignKeyObserver {
            NotificationCenter.default.removeObserver(observer)
            resignKeyObserver = nil
        }
        recordingWindow = nil
        onRecord = nil
        if isRecording {
            isRecording = false
        }
    }

    /// 記録元ウィンドウが有効なキーフォーカスを持つ場合のみ、キーコードと修飾ビットを記録する。
    private func handleKeyDown(
        keyCode: UInt16,
        modifierFlags: NSEvent.ModifierFlags,
        windowNumber: Int
    ) -> Bool {
        guard isRecording else {
            return false
        }

        let app = NSApplication.shared
        guard app.modalWindow == nil,
              let targetWindow = recordingWindow,
              let keyWindow = app.keyWindow,
              windowNumber > 0,
              let eventWindow = app.window(withWindowNumber: windowNumber),
              eventWindow === targetWindow,
              keyWindow === targetWindow
        else {
            stopRecording()
            return false
        }

        let mask = Self.cgModifierMask(from: modifierFlags)
        // 修飾キーなしの Esc は記録キャンセルとして扱う。
        if keyCode == 53 && mask == 0 {
            stopRecording()
            return true
        }

        let callback = onRecord
        stopRecording()
        callback?(keyCode, mask)
        return true
    }

    /// NSEvent.ModifierFlags を Core 契約（bit 17..20）の UInt64 へ変換する。
    private static func cgModifierMask(from flags: NSEvent.ModifierFlags) -> UInt64 {
        var result: UInt64 = 0
        if flags.contains(.shift) { result |= (1 << 17) }
        if flags.contains(.control) { result |= (1 << 18) }
        if flags.contains(.option) { result |= (1 << 19) }
        if flags.contains(.command) { result |= (1 << 20) }
        return result
    }
}

/// ショートカット表示と記録開始ボタンを提供するビュー。
struct ShortcutRecorderView: View {
    let keyCode: UInt16
    let modifiers: UInt64
    let onCommit: (UInt16, UInt64) -> Void

    @StateObject private var recorder = ShortcutRecorderController()

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Text(ShortcutName.describe(code: keyCode, flags: modifiers))
                    .font(.system(.body, design: .monospaced).weight(.semibold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(M785Theme.deepNavy.opacity(0.10))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .stroke(recorder.isRecording ? M785Theme.tealAccent : M785Theme.cardBorder, lineWidth: recorder.isRecording ? 2 : 1)
                    )

                if recorder.isRecording {
                    Button(L10n.text("記録をキャンセル")) {
                        recorder.stopRecording()
                    }
                    .controlSize(.small)
                } else {
                    Button(L10n.text("ショートカットを記録")) {
                        recorder.startRecording(onRecord: onCommit)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(M785Theme.tealAccent)
                    .controlSize(.small)
                }
            }

            Text(
                recorder.isRecording
                    ? L10n.text("設定したいキーの組み合わせを押してください（Esc でキャンセル）。")
                    : L10n.text("記録ボタンを押した間だけこの画面でキーコードと修飾キーを取得します。")
            )
            .font(.caption)
            .foregroundStyle(recorder.isRecording ? M785Theme.tealAccent : .secondary)
        }
        .onDisappear {
            recorder.stopRecording()
        }
    }
}

/// マウスボタン送信（0始まりインデックス）の選択ビュー。
struct MouseButtonPickerView: View {
    let selectedIndex: Int
    let onChange: (Int) -> Void

    var body: some View {
        HStack {
            Text(L10n.text("送信するボタン"))
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            Picker(
                L10n.text("送信するボタン"),
                selection: Binding(
                    get: { selectedIndex },
                    set: { onChange($0) }
                )
            ) {
                ForEach(PhysicalButton.allCases) { button in
                    Text(L10n.text("\(button.title)（ボタン \(button.rawValue)）")).tag(button.cgIndex)
                }
            }
            .labelsHidden()
            .frame(maxWidth: 240)
        }
    }
}

/// macOS システム操作（SystemAction）の選択ビュー。
struct SystemActionPickerView: View {
    let selected: SystemAction
    let onChange: (SystemAction) -> Void

    var body: some View {
        HStack {
            Text(L10n.text("システム操作"))
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            Picker(
                L10n.text("システム操作"),
                selection: Binding(
                    get: { selected },
                    set: { onChange($0) }
                )
            ) {
                ForEach(SystemAction.allCases) { item in
                    Text(item.title).tag(item)
                }
            }
            .labelsHidden()
            .frame(maxWidth: 240)
        }
    }
}

/// 起動対象アプリ（.app）を選択するビュー。
struct AppLaunchPickerView: View {
    let appPath: String
    let onChange: (String) -> Void

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(URL(fileURLWithPath: appPath).deletingPathExtension().lastPathComponent)
                    .font(.subheadline.weight(.medium))
                Text(appPath)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer()
            Button(L10n.text("アプリを選択…")) {
                pickApplication()
            }
            .controlSize(.small)
        }
    }

    private func pickApplication() {
        let panel = NSOpenPanel()
        panel.title = L10n.text("起動するアプリを選択")
        panel.allowedContentTypes = [.applicationBundle]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            onChange(url.path)
        }
    }
}

/// 複数操作（シーケンス：最大16手順・待ち時間0〜2000ms・入れ子最大4）の編集ビュー。
struct SequenceEditorView: View {
    let steps: [Step]
    let nextDepth: Int
    let onChange: ([Step]) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(L10n.text("手順一覧（\(steps.count)/\(SettingsLimits.maxSequenceSteps)）"))
                    .font(.caption.weight(.semibold))
                Spacer()
                Button(L10n.text("手順を追加")) {
                    var updated = steps
                    updated.append(Step(action: .passthrough, delayMs: 0))
                    onChange(updated)
                }
                .controlSize(.small)
                .disabled(steps.count >= SettingsLimits.maxSequenceSteps)
            }

            Text(L10n.text("実行中の複数操作は一時停止や中断操作でキャンセルできます。待ち時間は \(SettingsLimits.delayMsRange.lowerBound)〜\(SettingsLimits.delayMsRange.upperBound) ms で指定します。"))
                .font(.caption2)
                .foregroundStyle(.secondary)

            ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                SequenceStepRowView(
                    index: index,
                    totalCount: steps.count,
                    step: step,
                    depth: nextDepth,
                    onUpdate: { updatedStep in
                        var updated = steps
                        updated[index] = updatedStep
                        onChange(updated)
                    },
                    onMoveUp: {
                        guard index > 0 else { return }
                        var updated = steps
                        updated.swapAt(index, index - 1)
                        onChange(updated)
                    },
                    onMoveDown: {
                        guard index + 1 < steps.count else { return }
                        var updated = steps
                        updated.swapAt(index, index + 1)
                        onChange(updated)
                    },
                    onDelete: {
                        guard steps.count > 1 else { return }
                        var updated = steps
                        updated.remove(at: index)
                        onChange(updated)
                    }
                )
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.03)))
    }
}

/// シーケンス内の1手順を編集する行ビュー。
struct SequenceStepRowView: View {
    let index: Int
    let totalCount: Int
    let step: Step
    let depth: Int
    let onUpdate: (Step) -> Void
    let onMoveUp: () -> Void
    let onMoveDown: () -> Void
    let onDelete: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(L10n.text("手順 \(index + 1)"))
                    .font(.caption.weight(.bold))
                    .foregroundStyle(M785Theme.tealAccent)
                Spacer()
                Stepper(
                    L10n.text("待機: \(step.delayMs) ms"),
                    value: Binding(
                        get: { step.delayMs },
                        set: { newValue in
                            var updated = step
                            updated.delayMs = min(
                                max(newValue, SettingsLimits.delayMsRange.lowerBound),
                                SettingsLimits.delayMsRange.upperBound
                            )
                            onUpdate(updated)
                        }
                    ),
                    in: SettingsLimits.delayMsRange,
                    step: 50
                )
                .font(.caption)

                Button(action: onMoveUp) { Image(systemName: "chevron.up") }
                    .buttonStyle(.borderless)
                    .disabled(index == 0)
                Button(action: onMoveDown) { Image(systemName: "chevron.down") }
                    .buttonStyle(.borderless)
                    .disabled(index + 1 >= totalCount)
                Button(role: .destructive, action: onDelete) { Image(systemName: "trash") }
                    .buttonStyle(.borderless)
                    .disabled(totalCount <= 1)
            }

            ActionEditorView(
                action: step.action,
                context: .sequenceStep(depth: depth),
                availableMenus: [],
                onCreateDefaultMenu: { nil },
                onChange: { newAction in
                    var updated = step
                    updated.action = newAction
                    onUpdate(updated)
                }
            )
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 8).fill(M785Theme.cardBackground))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(M785Theme.cardBorder, lineWidth: 1))
    }
}

/// 押しながら動かすジェスチャー（しきい値と5方向アクション）の編集ビュー。
struct GestureEditorView: View {
    let binding: GestureBinding
    let availableMenus: [RadialMenu]
    let onCreateDefaultMenu: () -> RadialMenuID?
    let onChange: (GestureBinding) -> Void

    @State private var thresholdDraft: Double = 45
    private static let orderedDirections: [GestureDirection] = [.tap, .up, .down, .left, .right]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(L10n.text("判定距離（しきい値）"))
                        .font(.caption.weight(.semibold))
                    Spacer()
                    Text("\(Int(thresholdDraft.rounded())) px")
                        .font(.caption.monospacedDigit().weight(.semibold))
                }
                Slider(value: $thresholdDraft, in: 15...200, step: 5) { editing in
                    if !editing {
                        var updated = binding
                        updated.thresholdPx = thresholdDraft.rounded()
                        onChange(updated)
                    }
                }
            }

            ForEach(Self.orderedDirections, id: \.self) { direction in
                VStack(alignment: .leading, spacing: 6) {
                    Text(L10n.text("方向: \(direction.title)"))
                        .font(.caption.weight(.bold))
                        .foregroundStyle(M785Theme.tealAccent)
                    ActionEditorView(
                        action: binding.actions[direction] ?? (direction == .tap ? .passthrough : .none),
                        context: .gestureDirection,
                        availableMenus: availableMenus,
                        onCreateDefaultMenu: onCreateDefaultMenu,
                        onChange: { newAction in
                            var updated = binding
                            updated.actions[direction] = newAction
                            onChange(updated)
                        }
                    )
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.03)))
            }
        }
        .onAppear {
            thresholdDraft = binding.thresholdPx
        }
        .onChange(of: binding.thresholdPx) { _, newValue in
            thresholdDraft = newValue
        }
    }
}

/// ボタンやジェスチャーに割り当てるアクションメニューを選択するビュー。
struct RadialMenuSelectionView: View {
    let selectedMenuID: RadialMenuID
    let availableMenus: [RadialMenu]
    let onCreateDefaultMenu: () -> RadialMenuID?
    let onSelect: (RadialMenuID) -> Void

    var body: some View {
        if availableMenus.isEmpty {
            HStack {
                Text(L10n.text("利用可能なアクションメニューがありません。"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button(L10n.text("標準メニューを作成")) {
                    if let created = onCreateDefaultMenu() {
                        onSelect(created)
                    }
                }
                .controlSize(.small)
            }
        } else {
            HStack {
                Text(L10n.text("表示するメニュー"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Picker(
                    L10n.text("表示するメニュー"),
                    selection: Binding(
                        get: { selectedMenuID },
                        set: { onSelect($0) }
                    )
                ) {
                    ForEach(Array(availableMenus.enumerated()), id: \.element.id) { index, menu in
                        Text(L10n.text("アクションメニュー \(index + 1)（\(menu.items.count)項目）"))
                            .tag(menu.id)
                    }
                }
                .labelsHidden()
                .frame(maxWidth: 260)
            }
        }
    }
}
