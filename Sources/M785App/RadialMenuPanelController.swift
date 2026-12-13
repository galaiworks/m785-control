import AppKit
import CoreGraphics
import M785Core
import SwiftUI

/// 前面アプリのフォーカスを奪わずに操作できる非アクティブ化 NSPanel。
@MainActor
final class NonActivatingRadialPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// 非アクティブ状態でも最初の1クリックで SwiftUI ボタンへ反応させる HostingView。
@MainActor
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }
}

/// 放射メニューのオーバーレイ表示・画面内クランプ・各種キャンセル監視を管理するコントローラ。
@MainActor
final class RadialMenuPanelController {
    private let panelSize = CGSize(width: 340, height: 340)

    private var panel: NonActivatingRadialPanel?
    private var localMonitor: Any?
    private var globalMonitor: Any?
    private var appSwitchObserver: NSObjectProtocol?
    private var stateMonitorTask: Task<Void, Never>?
    private var stateProvider: (() -> EngineState)?
    private var completion: ((RadialItem?) -> Void)?

    /// 放射メニューをポインター付近（画面内収まり）に表示する。
    func present(
        menu: RadialMenu,
        near screenPoint: CGPoint,
        stateProvider: @escaping @MainActor () -> EngineState,
        onComplete: @escaping @MainActor (RadialItem?) -> Void
    ) {
        // すでに開いている場合は前の要求を取り消してから新しいパネルを開く。
        cancelIfOpen()

        self.stateProvider = stateProvider
        self.completion = onComplete

        let overlayView = RadialMenuOverlayView(
            items: menu.items,
            onSelect: { [weak self] item in
                self?.finish(with: item)
            },
            onCancel: { [weak self] in
                self?.finish(with: nil)
            }
        )

        let hostingView = FirstMouseHostingView(rootView: overlayView)
        hostingView.frame = CGRect(origin: .zero, size: panelSize)

        let targetOrigin = clampedOrigin(near: screenPoint, size: panelSize)
        let newPanel = NonActivatingRadialPanel(
            contentRect: CGRect(origin: targetOrigin, size: panelSize),
            styleMask: [.nonactivatingPanel, .borderless],
            backing: .buffered,
            defer: false
        )
        newPanel.isFloatingPanel = true
        newPanel.level = .popUpMenu
        newPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        newPanel.backgroundColor = .clear
        newPanel.isOpaque = false
        newPanel.hasShadow = false
        newPanel.hidesOnDeactivate = false
        newPanel.becomesKeyOnlyIfNeeded = true
        newPanel.ignoresMouseEvents = false
        newPanel.contentView = hostingView
        newPanel.orderFrontRegardless()

        panel = newPanel
        installDismissMonitors()
        startStateMonitor()
    }

    /// エンジン状態が動作継続不可に変わっていたらパネルを閉じて取り消す。
    func closeIfUnavailable(state: EngineState) {
        guard panel != nil else { return }
        if Self.shouldDismiss(for: state) {
            finish(with: nil)
        }
    }

    /// 開いているパネルがあれば取消扱いで閉じる。
    func cancelIfOpen() {
        guard panel != nil || completion != nil else { return }
        finish(with: nil)
    }

    /// stopped / needsPermission / deviceAbsent / failed でパネルを閉じる判定。
    static func shouldDismiss(for state: EngineState) -> Bool {
        switch state {
        case .running:
            return false
        case .stopped, .needsPermission, .deviceAbsent, .failed:
            return true
        }
    }

    /// 選択または取消を1回だけ通知し、パネルと監視をすべて片付ける。
    private func finish(with item: RadialItem?) {
        let pendingCompletion = completion
        completion = nil
        stateProvider = nil

        stateMonitorTask?.cancel()
        stateMonitorTask = nil

        if let monitor = localMonitor {
            NSEvent.removeMonitor(monitor)
            localMonitor = nil
        }
        if let monitor = globalMonitor {
            NSEvent.removeMonitor(monitor)
            globalMonitor = nil
        }
        if let observer = appSwitchObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
            appSwitchObserver = nil
        }

        panel?.orderOut(nil)
        panel?.close()
        panel = nil

        pendingCompletion?(item)
    }

    /// Esc キー・外側クリック・前面アプリ切替で取消するための監視を登録する。
    private func installDismissMonitors() {
        let mask: NSEvent.EventTypeMask = [.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown]

        localMonitor = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
            let eventType = event.type
            let keyCode: UInt16 = eventType == .keyDown ? event.keyCode : 0
            let shouldConsume = MainActor.assumeIsolated {
                self?.handleMonitorEvent(type: eventType, keyCode: keyCode) ?? false
            }
            return shouldConsume ? nil : event
        }

        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] event in
            let eventType = event.type
            let keyCode: UInt16 = eventType == .keyDown ? event.keyCode : 0
            MainActor.assumeIsolated {
                _ = self?.handleMonitorEvent(type: eventType, keyCode: keyCode)
            }
        }

        appSwitchObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.finish(with: nil)
            }
        }
    }

    /// パネル表示中は定期的にエンジン状態を監視し、停止や異常時に自動で閉じる。
    private func startStateMonitor() {
        stateMonitorTask?.cancel()
        stateMonitorTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(150))
                guard !Task.isCancelled, let self else { break }
                let state = self.stateProvider?() ?? .stopped
                if Self.shouldDismiss(for: state) {
                    self.finish(with: nil)
                    break
                }
            }
        }
    }

    /// Esc 押下またはパネル外側クリック時にキャンセルを実行する。
    private func handleMonitorEvent(type: NSEvent.EventType, keyCode: UInt16) -> Bool {
        guard let currentPanel = panel else { return false }

        if type == .keyDown {
            if keyCode == 53 {
                finish(with: nil)
                return true
            }
            return false
        }

        let mousePoint = NSEvent.mouseLocation
        if !currentPanel.frame.contains(mousePoint) {
            finish(with: nil)
            return false
        }
        return false
    }

    /// Quartz / Cocoa どちらの座標系で渡されてもポインター付近へ揃え、画面内へクランプする。
    private func clampedOrigin(near requestedPoint: CGPoint, size: CGSize) -> CGPoint {
        let cocoaCenter = resolveCocoaPoint(from: requestedPoint)
        let screen = NSScreen.screens.first(where: { $0.frame.contains(cocoaCenter) })
            ?? NSScreen.main
            ?? NSScreen.screens.first
        let visible = screen?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1280, height: 800)

        let rawX = cocoaCenter.x - size.width / 2
        let rawY = cocoaCenter.y - size.height / 2

        let minX = visible.minX + 8
        let maxX = max(minX, visible.maxX - size.width - 8)
        let minY = visible.minY + 8
        let maxY = max(minY, visible.maxY - size.height - 8)

        return CGPoint(
            x: min(max(rawX, minX), maxX),
            y: min(max(rawY, minY), maxY)
        )
    }

    /// CGEvent 由来の左上原点座標と Cocoa 左下原点座標の差異を安全に吸収する。
    private func resolveCocoaPoint(from point: CGPoint) -> CGPoint {
        let mouseLocation = NSEvent.mouseLocation
        let directDistance = hypot(point.x - mouseLocation.x, point.y - mouseLocation.y)
        if directDistance < 120 {
            return point
        }

        let primaryScreen = NSScreen.screens.first(where: { $0.frame.origin == .zero }) ?? NSScreen.screens.first
        let primaryHeight = primaryScreen?.frame.height ?? 0
        let flipped = CGPoint(x: point.x, y: primaryHeight - point.y)
        let flippedDistance = hypot(flipped.x - mouseLocation.x, flipped.y - mouseLocation.y)
        if flippedDistance < 120 {
            return flipped
        }

        if NSScreen.screens.contains(where: { $0.frame.contains(flipped) }) {
            return flipped
        }
        return point
    }
}

/// 放射状に2〜8項目を並べる SwiftUI オーバーレイ。
struct RadialMenuOverlayView: View {
    let items: [RadialItem]
    let onSelect: (RadialItem) -> Void
    let onCancel: () -> Void

    @State private var hoveredID: UUID?

    private let ringRadius: CGFloat = 108

    var body: some View {
        ZStack {
            Circle()
                .fill(M785Theme.deepNavy.opacity(0.90))
                .frame(width: 288, height: 288)
                .overlay(
                    Circle()
                        .stroke(M785Theme.brightTeal.opacity(0.55), lineWidth: 1.5)
                )
                .shadow(color: .black.opacity(0.35), radius: 18, y: 8)

            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                let position = nodeOffset(index: index, count: items.count)
                RadialMenuNodeButton(
                    item: item,
                    isHovered: hoveredID == item.id,
                    onHoverChanged: { hovering in
                        hoveredID = hovering ? item.id : (hoveredID == item.id ? nil : hoveredID)
                    },
                    onTap: {
                        onSelect(item)
                    }
                )
                .offset(x: position.x, y: position.y)
            }

            Button(action: onCancel) {
                VStack(spacing: 3) {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .bold))
                    Text(centerLabel)
                        .font(.caption2.weight(.medium))
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                }
                .foregroundStyle(.white)
                .frame(width: 78, height: 78)
                .background(
                    Circle()
                        .fill(M785Theme.slateNavy)
                )
                .overlay(
                    Circle()
                        .stroke(M785Theme.brightTeal.opacity(0.7), lineWidth: 1.5)
                )
            }
            .buttonStyle(.plain)
            .help(L10n.text("キャンセル（Esc）"))
        }
        .frame(width: 340, height: 340)
    }

    private var centerLabel: String {
        if let hoveredID, let item = items.first(where: { $0.id == hoveredID }) {
            return LocalizedUserNames.menuItem(item)
        }
        return L10n.text("キャンセル")
    }

    /// 項目数に応じて12時方向から時計回りに均等配置する座標を計算する。
    private func nodeOffset(index: Int, count: Int) -> CGPoint {
        let safeCount = max(count, 1)
        let angle = (-Double.pi / 2.0) + (2.0 * Double.pi * Double(index) / Double(safeCount))
        return CGPoint(
            x: CGFloat(cos(angle)) * ringRadius,
            y: CGFloat(sin(angle)) * ringRadius
        )
    }
}

/// 放射メニュー上の個別項目ボタン。
struct RadialMenuNodeButton: View {
    let item: RadialItem
    let isHovered: Bool
    let onHoverChanged: (Bool) -> Void
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            VStack(spacing: 4) {
                Image(systemName: item.symbolName?.isEmpty == false ? (item.symbolName ?? "circle") : "circle")
                    .font(.system(size: 16, weight: .semibold))
                Text(LocalizedUserNames.menuItem(item))
                    .font(.caption2.weight(.semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(isHovered ? M785Theme.deepNavy : .white)
            .frame(width: 74, height: 58)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(isHovered ? M785Theme.brightTeal : Color.white.opacity(0.12))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(isHovered ? Color.white : M785Theme.brightTeal.opacity(0.45), lineWidth: 1.2)
            )
        }
        .buttonStyle(.plain)
        .onHover(perform: onHoverChanged)
    }
}
