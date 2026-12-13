import AppKit
import ApplicationServices
import CoreGraphics
import M785Core

@MainActor public final class InputEngine: EngineControlling {
    public private(set) var state: EngineState = .stopped
    public var onRadialMenuRequest: ((RadialMenuID, CGPoint) -> Void)?
    private var settings = AppSettings.defaults
    private let registry = TargetServiceRegistry()
    private var router = DeviceEventRouter()
    private let executor: ActionExecutor
    private let nativePointer: NativePointerController
    private let nativeWithoutTapForTesting: Bool
    private let selfTestEnvironment: (() -> ActionSelfTestEnvironment)?
    private let selfTestWait: @MainActor () async throws -> Void
    private var selfTestGeneration: UInt64 = 0
    private var activeSelfTest: UUID?
    private var snapshot = DiagnosticsSnapshot()
    private var pendingDiagnostics = DeferredDiagnosticsBuffer()
    private var held = HeldActionTable()
    private var keyboardHolds = KeyboardButtonHolds()
    private var gestures: [String: GestureRecognizer] = [:]
    private var pendingMenu: (RadialMenuID, String?)?
    private var tap: CFMachPort?
    private var tapSource: CFRunLoopSource?
    private var healthTimer: Timer?
    private var smoothTimer: Timer?
    private var smoothX: Double = 0
    private var smoothY: Double = 0
    private var smoothRemainderX: Double = 0
    private var smoothRemainderY: Double = 0
    private var observers: [NSObjectProtocol] = []
    private var disabledAt: [Date] = []
    private var wakeResumeController: WakeResumeController?

    public convenience init() {
        self.init(executor: ActionExecutor(), nativePointerForTesting: NativePointerController())
    }

    /// 内部テストでは投稿先と前提条件だけを差し替える。実サービスは開かない。
    init(executor: ActionExecutor, selfTestEnvironment: (() -> ActionSelfTestEnvironment)? = nil,
         selfTestWait: (@MainActor () async throws -> Void)? = nil,
         targetServiceIDsForTesting: Set<UInt64> = [], nativePointerForTesting: NativePointerController? = nil,
         nativeWithoutTapForTesting: Bool = false) {
        self.executor = executor
        self.nativeWithoutTapForTesting = nativeWithoutTapForTesting
        self.nativePointer = nativePointerForTesting ?? NativePointerController(
            transport: UnavailablePointerTransport(),
            journalURL: FileManager.default.temporaryDirectory.appendingPathComponent("M785-test-\(UUID().uuidString)/pointer.json"),
            bootID: "test")
        self.selfTestEnvironment = selfTestEnvironment
        self.selfTestWait = selfTestWait ?? { try await Task.sleep(for: .milliseconds(80)) }
        registry.onChange = { [weak self] ids in self?.devicesChanged(ids) }
        executor.onMessage = { [weak self] text in self?.log(.action, text) }
        let center = NSWorkspace.shared.notificationCenter
        wakeResumeController = WakeResumeController(notificationCenter: center, snapshot: { [weak self] in
            guard let self else { return .init(enabled: false, hadTap: false, state: .stopped) }
            return .init(enabled: self.settings.enabled, hadTap: self.tap != nil, state: self.state)
        }, stop: { [weak self] in self?.stop() }, start: { [weak self] in self?.startSession() })
        observers.append(center.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.pendingMenu = nil; self?.cancelSmooth(); self?.updatePointerSettings() }
        })
        observers.append(NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.stop() }
        })
        router.targetServiceIDs = targetServiceIDsForTesting
        nativePointer.onMessage = { [weak self] message in self?.log(.tap, .message(.init(key: message))) }
    }
    /// 起動要求時にだけ権限を照会する。OSの許可ダイアログを自動承認しない。
    public func start() async {
        startSession()
    }
    /// 権限照会からtap作成までをmain上の一処理にし、途中の再開競合を作らない。
    private func startSession() {
        stop()
        guard executor.outstandingActionCount == 0 else { return }
        snapshot = .init()
        pendingDiagnostics = .init()
        let missing = missingPermissions()
        guard missing.isEmpty else { setState(.needsPermission(missing)); return }
        registry.start()
        router.targetServiceIDs = registry.ids
        let events: [CGEventType] = [.leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp, .otherMouseDown, .otherMouseUp,
                                     .mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged, .scrollWheel, .keyDown, .keyUp]
        let mask = events.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << $1.rawValue) }
        let context = Unmanaged.passUnretained(self).toOpaque()
        let callback: CGEventTapCallBack = { _, type, event, context in
            guard let context else { return Unmanaged.passUnretained(event) }
            let pass = MainActor.assumeIsolated {
                Unmanaged<InputEngine>.fromOpaque(context).takeUnretainedValue().receive(type, event) != nil
            }
            return pass ? Unmanaged.passUnretained(event) : nil
        }
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                          eventsOfInterest: mask, callback: callback, userInfo: context) else {
            nativePointer.restoreAll(); registry.stop(); setState(.failed("入力監視を開始できません。権限を確認してください。")); return
        }
        tap = port
        tapSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), tapSource, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        disabledAt = []
        setState(registry.ids.isEmpty ? .deviceAbsent : .running)
        snapshot.deviceConnected = !registry.ids.isEmpty
        healthTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkHealth() }
        }
        log(.tap, .started(settings.enabled))
        updatePointerSettings()
    }
    public func stop() {
        nativePointer.restoreAll()
        wakeResumeController?.cancel()
        if let tap { CGEvent.tapEnable(tap: tap, enable: false); CFMachPortInvalidate(tap) }
        if let source = tapSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        tap = nil; tapSource = nil
        healthTimer?.invalidate(); healthTimer = nil
        let released = cleanup()
        registry.stop(); router.targetServiceIDs = []
        setState(released ? .stopped : .failed("合成キーを解放できなかったため、操作設定を停止しました。"))
    }
    /// 押下時に確定したアクションは維持し、次の押下から新しい設定を使う。
    public func apply(_ newSettings: AppSettings) {
        do { try SettingsValidator.validate(newSettings) }
        catch { log(.action, .message(.init(key: error.localizedDescription))); return }
        if activeSelfTest != nil, !cleanup() { stop() }
        if !newSettings.enabled {
            wakeResumeController?.cancel()
        }
        if settings.enabled && !newSettings.enabled { cleanup() }
        settings = newSettings
        updatePointerSettings(explicit: true)
        pendingMenu = nil
        cancelSmooth()
    }
    public func diagnostics() -> DiagnosticsSnapshot {
        // 停止中も接続状態は表示する。機器を開くことや入力変換は行わない。
        if tap == nil && !nativeWithoutTapForTesting { registry.refresh(); router.targetServiceIDs = registry.ids }
        snapshot.recent.append(contentsOf: pendingDiagnostics.drain())
        if snapshot.recent.count > SettingsLimits.maxRecentDiagnostics {
            snapshot.recent.removeFirst(snapshot.recent.count - SettingsLimits.maxRecentDiagnostics)
        }
        var result = snapshot
        result.state = state; result.deviceConnected = !router.targetServiceIDs.isEmpty
        result.heldActions = max(held.count, executor.outstandingActionCount)
        result.pointerAdjustmentFailed = nativePointer.hasFailure
        return result
    }

    /// UIの専用窓から論理入力だけを与え、実際の送信経路を通す。物理成功とは区別する。
    public func runActionSelfTest(button: PhysicalButton, isTargetReady: @escaping @MainActor () -> Bool) async -> ActionSelfTestResult {
        let environment = selfTestEnvironment?() ?? ActionSelfTestEnvironment(
            enabled: settings.enabled, tapEnabled: tap.map { CGEvent.tapIsEnabled(tap: $0) } ?? false,
            connected: !router.targetServiceIDs.isEmpty, permissionsGranted: missingPermissions().isEmpty,
            ownAppIsFront: NSApp?.isActive == true && NSWorkspace.shared.frontmostApplication?.bundleIdentifier == Bundle.main.bundleIdentifier,
            running: state == .running, heldCount: max(held.count, executor.outstandingActionCount))
        guard environment.isReady, activeSelfTest == nil, held.count == 0, executor.outstandingActionCount == 0,
              isTargetReady() else { return .refused("操作テストの前提条件を満たしていません。") }
        let profile = ProfileResolver.resolve(settings: settings, bundleID: NSWorkspace.shared.frontmostApplication?.bundleIdentifier)
        let action = profile.buttons[button] ?? .passthrough
        switch action {
        case .keyCombo, .none: break
        case let .systemAction(value):
            switch value {
            case .back, .forward, .spaceLeft, .spaceRight, .missionControl, .appExpose, .showDesktop, .screenshot: break
            default: return .unsupported(action)
            }
        default: return .unsupported(action)
        }
        guard let event = CGEvent(source: nil) else { return .refused("操作テスト用のイベントを生成できません。") }
        let generation = selfTestGeneration
        let request = UUID()
        activeSelfTest = request
        defer { if activeSelfTest == request { activeSelfTest = nil } }
        // 番兵IDは保持表だけに使い、ハードウェア入力としてグローバル投稿しない。
        let serviceID = UInt64.max
        let key = "\(serviceID):\(button.rawValue)"
        guard isTargetReady() else { return .refused("操作テストの前提条件を満たしていません。") }
        _ = held.press(serviceID: serviceID, button: button, action: action)
        var before = executor.transmissionCounts
        _ = down(action, key: key, event: event)
        var posted = executor.transmissionCounts.posted - before.posted
        var failed = executor.transmissionCounts.failed - before.failed
        var cancelled = false
        do { try await selfTestWait() } catch { cancelled = true }
        // 停止・切断・再読込でcleanup済みなら、後から新しい所有を解放しない。
        guard generation == selfTestGeneration, activeSelfTest == request else { return .cancelled }
        before = executor.transmissionCounts
        if let captured = held.release(serviceID: serviceID, button: button) {
            _ = up(captured, key: key, button: button, event: event)
        }
        posted += executor.transmissionCounts.posted - before.posted
        failed += executor.transmissionCounts.failed - before.failed
        if executor.outstandingActionCount > 0 {
            before = executor.transmissionCounts
            let released = cleanup()
            posted += executor.transmissionCounts.posted - before.posted
            failed += executor.transmissionCounts.failed - before.failed
            if !released { stop(); return .releaseFailed(executor.unreleasedKeyCodes) }
        }
        log(.action, .selfTest(posted: posted, failed: failed))
        if cancelled || Task.isCancelled { return .cancelled }
        return .executed(action: action, profile: profile.name, posted: posted, failed: failed)
    }
    public func radialMenuDidSelect(_ item: RadialItem?) {
        defer { pendingMenu = nil }
        guard let (id, originalApp) = pendingMenu, settings.enabled, tap != nil, !router.targetServiceIDs.isEmpty,
              NSWorkspace.shared.frontmostApplication?.bundleIdentifier == originalApp,
              let item, settings.menus.first(where: { $0.id == id })?.items.contains(item) == true else { return }
        executor.pulse(item.action, at: CGEvent(source: nil)?.location ?? .zero)
    }
    private func setState(_ state: EngineState) { self.state = state; snapshot.state = state }
    private func missingPermissions() -> Set<Permission> {
        var result: Set<Permission> = []
        if !AXIsProcessTrusted() { result.insert(.accessibility) }
        if !CGPreflightListenEventAccess() { result.insert(.inputMonitoring) }
        if !CGPreflightPostEventAccess() { result.insert(.postEvent) }
        return result
    }
    private func checkHealth() {
        let missing = missingPermissions()
        if !missing.isEmpty { stop(); setState(.needsPermission(missing)); return }
        registry.refresh()
    }
    func devicesChanged(_ ids: Set<UInt64>) {
        if !router.targetServiceIDs.subtracting(ids).isEmpty, !cleanup() { stop(); return }
        router.targetServiceIDs = ids
        updatePointerSettings()
        snapshot.deviceConnected = !ids.isEmpty
        if tap != nil { setState(ids.isEmpty ? .deviceAbsent : .running) }
        log(.hid, .devices(ids.count))
    }
    @discardableResult private func cleanup() -> Bool {
        selfTestGeneration &+= 1
        activeSelfTest = nil
        _ = held.releaseAll()
        keyboardHolds.clear()
        gestures.removeAll(); pendingMenu = nil
        executor.releaseAll(); cancelSmooth()
        let released = executor.outstandingActionCount == 0
        if !released {
            setState(.failed("合成キーを解放できなかったため、操作設定を停止しました。"))
        }
        return released
    }
    private func log(_ source: DiagnosticEvent.Source, _ message: InputDiagnosticMessage) {
        pendingDiagnostics.append(source, message)
    }
    /// 非対象・識別不能・自作イベントは必ず透過する。時刻相関や直前の機器を推測しない。
    func receive(_ type: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            guard cleanup() else { stop(); return Unmanaged.passUnretained(event) }
            disabledAt = disabledAt.filter { Date().timeIntervalSince($0) < 60 }; disabledAt.append(Date())
            if disabledAt.count >= 3 { stop(); setState(.failed("入力監視が繰り返し停止したため、一時停止しました。")) }
            else if let tap { CGEvent.tapEnable(tap: tap, enable: true); log(.tap, .message("入力監視を再開しました。")) }
            return Unmanaged.passUnretained(event)
        }
        let id = SenderIDReader.read(event)
        let decision = router.route(senderID: id, isSelfGenerated: event.getIntegerValueField(.eventSourceUserData) == SyntheticEvent.marker)
        guard decision == .handle, let id else {
            snapshot.passedThrough += 1
            // 非対象のキーコードは読まない。消費したサイドの解放を判別できなければ停止・解放する。
            if type == .keyUp, keyboardHolds.shouldStopOnUnmatchedKeyUp(isSelfGenerated: event.getIntegerValueField(.eventSourceUserData) == SyntheticEvent.marker, senderIsKnownOtherDevice: registry.isKnownOtherDevice(id)) {
                stop()
                setState(.failed("サイドボタンの解放機器を確認できなかったため、操作設定を停止しました。"))
                log(.tap, .message("合成キーとボタンを解放し、すべての入力を通常動作へ戻しました。"))
            }
            let isRelease = [.leftMouseUp, .rightMouseUp, .otherMouseUp].contains(type)
            let buttonNumber = Int(event.getIntegerValueField(.mouseEventButtonNumber))
            if isRelease, event.getIntegerValueField(.eventSourceUserData) != SyntheticEvent.marker,
               let button = PhysicalButton(rawValue: buttonNumber + 1), held.requiresCleanupForUnmatchedRelease(button: button) {
                stop()
                setState(.failed("解放入力の機器を確認できなかったため、操作設定を停止しました。"))
                log(.tap, .message("合成キーとボタンを解放し、すべての入力を通常動作へ戻しました。"))
            }
            if type == .scrollWheel, event.getIntegerValueField(.eventSourceUserData) != SyntheticEvent.marker { cancelSmooth() }
            return Unmanaged.passUnretained(event)
        }
        snapshot.matched += 1
        let keyboard = KeyboardButtonInput.decode(type, event: event, decision: decision)
        if (type == .keyDown || type == .keyUp), keyboard == nil { return Unmanaged.passUnretained(event) }
        let isDown = [.leftMouseDown, .rightMouseDown, .otherMouseDown].contains(type) || keyboard?.pressed == true
        let isUp = [.leftMouseUp, .rightMouseUp, .otherMouseUp].contains(type) || keyboard?.pressed == false
        // 本人の新しい押下を優先する。試験の遅いUpが本人の所有を解放しないよう先に取り消す。
        if isDown, activeSelfTest != nil, !cleanup() { stop(); return Unmanaged.passUnretained(event) }
        let index = keyboard?.button.cgIndex ?? Int(event.getIntegerValueField(.mouseEventButtonNumber))
        snapshot.recordButton(decision: decision, pressed: isDown, cgButton: index, now: Date())
        if isDown { log(.tap, .button(index + 1)) }
        let frontBundleID = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        let profile = ProfileResolver.resolve(settings: settings, bundleID: frontBundleID)
        if (isDown || isUp), let button = PhysicalButton(rawValue: index + 1) {
            if isDown {
                if let existing = held.action(serviceID: id, button: button) {
                    return existing == .passthrough ? Unmanaged.passUnretained(event) : nil
                }
                let action = settings.enabled ? (profile.buttons[button] ?? .passthrough) : .passthrough
                if keyboard != nil {
                    // 対象サイドだけの診断。通常キーボードのコード・文字・操作履歴は記録しない。
                    let repeated = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
                    let canonicalGlobal = profile.bundleID == nil && profile.name == "すべてのアプリ"
                    log(.action, .sideButton(button: button.rawValue, front: frontBundleID, profile: profile.name,
                                             isCanonicalGlobal: canonicalGlobal, action: action, repeated: repeated))
                }
                // 通常キーを保持表へ入れず、途中の設定変更から反復キーを新規押下にしない。
                if keyboard != nil, action == .passthrough || event.getIntegerValueField(.keyboardEventAutorepeat) != 0 {
                    return Unmanaged.passUnretained(event)
                }
                let captured = held.press(serviceID: id, button: button, action: action)
                let key = "\(id):\(button.rawValue)"
                if let keyboard { keyboardHolds.remember(key: key, serviceID: id, action: captured, native: keyboard.nativeAction) }
                return down(captured, key: key, event: event)
            }
            guard let captured = held.release(serviceID: id, button: button) else { return Unmanaged.passUnretained(event) }
            let key = "\(id):\(button.rawValue)"
            let nativeAction = keyboardHolds.release(key: key)
            return up(captured, key: key, button: button, event: event, nativeAction: nativeAction)
        }
        guard settings.enabled else { return Unmanaged.passUnretained(event) }
        if [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged].contains(type) {
            let prefix = "\(id):"
            let activeKeys = gestures.keys.filter { $0.hasPrefix(prefix) }
            if !activeKeys.isEmpty {
                for key in activeKeys { gestures[key]?.move(x: event.getDoubleValueField(.mouseEventDeltaX), y: event.getDoubleValueField(.mouseEventDeltaY)) }
                return nil
            }
            if type != .mouseMoved, let button = PhysicalButton(rawValue: index + 1), let action = held.action(serviceID: id, button: button) {
                DragTransform.apply(event, action: action)
            } else if type == .mouseMoved, let action = keyboardHolds.mouseDragAction(serviceID: id) {
                DragTransform.apply(event, action: action)
            }
        }
        if type == .scrollWheel { return scroll(event, settings: profile.scroll) }
        return Unmanaged.passUnretained(event)
    }

    /// 前面profileに対するOS感度だけを設定し、カーソル座標のイベント補正をしない。
    private func updatePointerSettings(explicit: Bool = false) {
        let profile = ProfileResolver.resolve(settings: settings, bundleID: NSWorkspace.shared.frontmostApplication?.bundleIdentifier)
        nativePointer.update(ids: router.targetServiceIDs, gain: profile.pointer.speed,
                             enabled: settings.enabled && (tap != nil || nativeWithoutTapForTesting), explicit: explicit)
    }
    private func down(_ action: Action, key: String, event: CGEvent) -> Unmanaged<CGEvent>? {
        switch action {
        case .passthrough: return Unmanaged.passUnretained(event)
        case .none: break
        case let .keyCombo(code, flags): executor.key(code, flags: flags, down: true)
        case let .mouseButton(button): executor.mouse(button, down: true, at: event.location)
        case .gesture: if gestures[key] == nil { gestures[key] = GestureRecognizer() }
        case let .radialMenu(id):
            guard pendingMenu == nil else { return nil }
            pendingMenu = (id, NSWorkspace.shared.frontmostApplication?.bundleIdentifier)
            onRadialMenuRequest?(id, event.location)
        default: executor.pulse(action, at: event.location)
        }
        return nil
    }
    private func up(_ action: Action, key: String, button: PhysicalButton, event: CGEvent, nativeAction: Action? = nil) -> Unmanaged<CGEvent>? {
        switch action {
        case .passthrough: return Unmanaged.passUnretained(event)
        case let .keyCombo(code, flags): executor.key(code, flags: flags, down: false)
        case let .mouseButton(button): executor.mouse(button, down: false, at: event.location)
        case let .gesture(binding):
            let gesture = gestures.removeValue(forKey: key) ?? GestureRecognizer()
            let direction = gesture.direction(threshold: binding.thresholdPx)
            let selected = binding.actions[direction] ?? (direction == .tap ? .passthrough : .none)
            if selected == .passthrough { executor.pulse(nativeAction ?? .mouseButton(button.cgIndex), at: event.location) }
            else if case let .radialMenu(id) = selected {
                guard pendingMenu == nil else { return nil }
                pendingMenu = (id, NSWorkspace.shared.frontmostApplication?.bundleIdentifier); onRadialMenuRequest?(id, event.location)
            } else { executor.pulse(selected, at: event.location) }
        default: break
        }
        return nil
    }
    private func scroll(_ event: CGEvent, settings: ScrollSettings) -> Unmanaged<CGEvent>? {
        let pointY = event.getDoubleValueField(.scrollWheelEventPointDeltaAxis1)
        let pointX = event.getDoubleValueField(.scrollWheelEventPointDeltaAxis2)
        if settings.smooth {
            let result = ScrollTransformer.transform(x: pointX == 0 ? event.getDoubleValueField(.scrollWheelEventDeltaAxis2) * 10 : pointX,
                                                     y: pointY == 0 ? event.getDoubleValueField(.scrollWheelEventDeltaAxis1) * 10 : pointY, settings: settings)
            smoothX += result.x; smoothY += result.y
            if smoothTimer == nil {
                smoothTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 120, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.smoothTick() } }
            }
            return nil
        }
        let axes: [(CGEventField, CGEventField)] = [(.scrollWheelEventDeltaAxis1, .scrollWheelEventDeltaAxis2), (.scrollWheelEventPointDeltaAxis1, .scrollWheelEventPointDeltaAxis2), (.scrollWheelEventFixedPtDeltaAxis1, .scrollWheelEventFixedPtDeltaAxis2)]
        // lineの書込はpoint/fixedも更新するため、全表現の元値を読んでから一度だけ変換する。
        let transformed = axes.map { vertical, horizontal in
            let result = ScrollTransformer.transform(x: event.getDoubleValueField(horizontal), y: event.getDoubleValueField(vertical), settings: settings)
            return (vertical: vertical, horizontal: horizontal, x: result.x, y: result.y)
        }
        for delta in transformed {
            event.setDoubleValueField(delta.vertical, value: delta.y); event.setDoubleValueField(delta.horizontal, value: delta.x)
        }
        return Unmanaged.passUnretained(event)
    }
    private func smoothTick() {
        guard settings.enabled, tap != nil, !router.targetServiceIDs.isEmpty else { cancelSmooth(); return }
        let x = smoothX * 0.35, y = smoothY * 0.35
        smoothX -= x; smoothY -= y
        smoothRemainderX += x; smoothRemainderY += y
        let ix = smoothRemainderX.rounded(.towardZero), iy = smoothRemainderY.rounded(.towardZero)
        smoothRemainderX -= ix; smoothRemainderY -= iy
        if ix != 0 || iy != 0 {
            let event = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2,
                                wheel1: Int32(clamping: Int(iy)), wheel2: Int32(clamping: Int(ix)), wheel3: 0)
            SyntheticEvent.post(event)
        }
        if abs(smoothX) + abs(smoothY) < 0.15 { cancelSmooth() }
    }
    private func cancelSmooth() {
        smoothTimer?.invalidate(); smoothTimer = nil
        smoothX = 0; smoothY = 0; smoothRemainderX = 0; smoothRemainderY = 0
    }
}
