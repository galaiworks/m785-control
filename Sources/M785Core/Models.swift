import Foundation
import CoreGraphics

public struct DeviceMatch: Sendable, Equatable {
    public static let m785dr = DeviceMatch(vendorID: 0x32c2, productID: 0x12, usagePage: 1, usage: 2)
    public let vendorID: Int
    public let productID: Int
    public let usagePage: Int
    public let usage: Int
}

public enum PhysicalButton: Int, Codable, Sendable, CaseIterable, Identifiable {
    case b1 = 1, b2, b3, b4, b5, b6, b7, b8
    public var id: Int { rawValue }
    public var cgIndex: Int { rawValue - 1 }
    public var title: String {
        switch self {
        case .b1: L10n.text("左クリック（仮）")
        case .b2: L10n.text("右クリック（仮）")
        case .b3: L10n.text("中央クリック（仮）")
        default: L10n.text("ボタン \(rawValue)")
        }
    }
}
public enum ScrollAxis: String, Codable, Sendable { case vertical, horizontal }
public enum GestureDirection: String, Codable, Sendable, CaseIterable {
    case up, down, left, right, tap
    public var title: String {
        switch self { case .up: L10n.text("上"); case .down: L10n.text("下"); case .left: L10n.text("左"); case .right: L10n.text("右"); case .tap: L10n.text("クリック") }
    }
}

public indirect enum Action: Codable, Sendable, Equatable {
    case passthrough
    case none
    case keyCombo(keyCode: UInt16, modifiers: UInt64)
    case mouseButton(Int)
    case systemAction(SystemAction)
    case launchApp(path: String)
    case sequence([Step])
    case gesture(GestureBinding)
    case radialMenu(RadialMenuID)

    public var title: String {
        switch self {
        case .passthrough: L10n.text("通常の動作")
        case .none: L10n.text("何もしない")
        case let .keyCombo(code, flags): ShortcutName.describe(code: code, flags: flags)
        case let .mouseButton(index): L10n.text("マウスボタン \(index + 1)")
        case let .systemAction(action): action.title
        case let .launchApp(path): L10n.text("\(URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent) を開く")
        case let .sequence(steps): L10n.text("複数の操作（\(steps.count)手順）")
        case .gesture: L10n.text("押しながら動かす")
        case .radialMenu: L10n.text("アクションメニュー")
        }
    }
}

public enum SystemAction: String, Codable, Sendable, CaseIterable, Identifiable {
    case missionControl, appExpose, launchpad, showDesktop, back, forward, spaceLeft, spaceRight
    case volumeUp, volumeDown, mute, playPause, screenshot
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .missionControl: "Mission Control"
        case .appExpose: L10n.text("アプリのウィンドウ一覧")
        case .launchpad: L10n.text("アプリ一覧")
        case .showDesktop: L10n.text("デスクトップを表示")
        case .back: L10n.text("戻る")
        case .forward: L10n.text("進む")
        case .spaceLeft: L10n.text("左の操作スペース")
        case .spaceRight: L10n.text("右の操作スペース")
        case .volumeUp: L10n.text("音量を上げる")
        case .volumeDown: L10n.text("音量を下げる")
        case .mute: L10n.text("消音")
        case .playPause: L10n.text("再生 / 一時停止")
        case .screenshot: L10n.text("範囲を選んでスクリーンショット")
        }
    }
}
public struct Step: Codable, Sendable, Equatable {
    public var action: Action
    public var delayMs: Int
    public init(action: Action, delayMs: Int = 0) { self.action = action; self.delayMs = delayMs }
}
public struct GestureBinding: Codable, Sendable, Equatable {
    public var thresholdPx: Double
    public var actions: [GestureDirection: Action]
    public init(thresholdPx: Double = 45, actions: [GestureDirection: Action] = [:]) {
        self.thresholdPx = thresholdPx; self.actions = actions
    }
}
public struct ScrollSettings: Codable, Sendable, Equatable {
    public var invertVertical: Bool
    public var invertHorizontal: Bool
    public var speed: Double
    public var smooth: Bool
    public init(invertVertical: Bool = false, invertHorizontal: Bool = false, speed: Double = 1, smooth: Bool = false) {
        self.invertVertical = invertVertical; self.invertHorizontal = invertHorizontal
        self.speed = speed; self.smooth = smooth
    }
}
public struct PointerSettings: Codable, Sendable, Equatable {
    public var speed: Double
    public init(speed: Double = 1) { self.speed = speed }
}
public struct Profile: Codable, Sendable, Identifiable, Equatable {
    public var id: UUID
    public var name: String
    public var bundleID: String?
    public var buttons: [PhysicalButton: Action]
    public var scroll: ScrollSettings
    public var pointer: PointerSettings
    public init(id: UUID = UUID(), name: String, bundleID: String? = nil,
                buttons: [PhysicalButton: Action] = [:], scroll: ScrollSettings = .init(), pointer: PointerSettings = .init()) {
        self.id = id; self.name = name; self.bundleID = bundleID
        self.buttons = buttons; self.scroll = scroll; self.pointer = pointer
    }
}
public struct RadialMenuID: Hashable, Codable, Sendable, RawRepresentable {
    public var rawValue: UUID
    public init(rawValue: UUID) { self.rawValue = rawValue }
}
public struct RadialItem: Codable, Sendable, Identifiable, Equatable {
    public var id: UUID
    public var title: String
    public var symbolName: String?
    public var action: Action
    public init(id: UUID = UUID(), title: String, symbolName: String? = nil, action: Action) {
        self.id = id; self.title = title; self.symbolName = symbolName; self.action = action
    }
}
public struct RadialMenu: Codable, Sendable, Identifiable, Equatable {
    public var id: RadialMenuID
    public var items: [RadialItem]
    public init(id: RadialMenuID = .init(rawValue: UUID()), items: [RadialItem]) { self.id = id; self.items = items }
}
public struct AppSettings: Codable, Sendable, Equatable {
    public static let currentSchemaVersion = 1
    public var schemaVersion: Int
    public var enabled: Bool
    public var profiles: [Profile]
    public var menus: [RadialMenu]
    public init(schemaVersion: Int = 1, enabled: Bool = false, profiles: [Profile] = [.init(name: "すべてのアプリ")], menus: [RadialMenu] = []) {
        self.schemaVersion = schemaVersion; self.enabled = enabled; self.profiles = profiles; self.menus = menus
    }
    public static var defaults: AppSettings {
        let menu = RadialMenu(items: [
            .init(title: "コピー", symbolName: "doc.on.doc", action: .keyCombo(keyCode: 8, modifiers: 1 << 20)),
            .init(title: "貼り付け", symbolName: "doc.on.clipboard", action: .keyCombo(keyCode: 9, modifiers: 1 << 20)),
            .init(title: "ウィンドウ一覧", symbolName: "rectangle.3.group", action: .systemAction(.missionControl)),
            .init(title: "画面を撮影", symbolName: "camera", action: .systemAction(.screenshot))
        ])
        // 新規導入だけへ実機で確定した操作を用意する。保存済みプロファイルには混ぜない。
        let global = Profile(name: "すべてのアプリ", buttons: [
            .b3: .systemAction(.missionControl),
            .b4: .systemAction(.back),
            .b5: .keyCombo(keyCode: 13, modifiers: 1 << 20)
        ])
        return .init(profiles: [global], menus: [menu])
    }
}
public enum SettingsLimits {
    public static let maxProfiles = 32
    public static let maxSequenceSteps = 16
    public static let maxNestingDepth = 4
    public static let maxRecentDiagnostics = 200
    public static let radialItemsRange = 2...8
    public static let delayMsRange = 0...2000
}
public enum EngineState: Sendable, Equatable {
    case stopped, needsPermission(Set<Permission>), deviceAbsent, running, failed(String)
    public var title: String {
        switch self {
        case .stopped: L10n.text("一時停止中")
        case .needsPermission: L10n.text("権限の設定が必要です")
        case .deviceAbsent: L10n.text("M785DRの接続を待っています")
        case .running: L10n.text("入力を確認しています")
        case let .failed(message): L10n.text(.init(key: message))
        }
    }
}
public enum Permission: String, Sendable, Hashable, CaseIterable { case accessibility, inputMonitoring, postEvent }
public enum HardwareFeature: String, Sendable, CaseIterable { case hardwareDPI, battery, firmwareUpdate }
public struct DiagnosticEvent: Sendable, Identifiable {
    public enum Source: String, Sendable { case hid, tap, correlation, action }
    public let id: UUID
    public let time: Date
    public let source: Source
    public let summary: String
    public init(id: UUID = UUID(), time: Date = Date(), source: Source, summary: String) {
        self.id = id; self.time = time; self.source = source; self.summary = summary
    }
}
public struct DiagnosticsSnapshot: Sendable {
    public var state: EngineState
    public var deviceConnected: Bool
    public var hidCallbacks: Int
    public var matched: Int
    public var passedThrough: Int
    public var heldActions: Int
    public var recent: [DiagnosticEvent]
    public var lastButton: PhysicalButton?
    public var lastButtonTime: Date?
    public var pointerAdjustmentFailed: Bool = false
    public init(state: EngineState = .stopped, deviceConnected: Bool = false, hidCallbacks: Int = 0,
                matched: Int = 0, passedThrough: Int = 0, heldActions: Int = 0, recent: [DiagnosticEvent] = [],
                lastButton: PhysicalButton? = nil, lastButtonTime: Date? = nil) {
        self.state = state; self.deviceConnected = deviceConnected; self.hidCallbacks = hidCallbacks
        self.matched = matched; self.passedThrough = passedThrough; self.heldActions = heldActions; self.recent = recent
        self.lastButton = lastButton; self.lastButtonTime = lastButtonTime
    }
    /// 対象IDが一致した押下だけを記録し、透過入力からボタンの対応を誤学習しない。
    public mutating func recordButton(decision: RouteDecision, pressed: Bool, cgButton: Int, now: Date) {
        guard decision == .handle, pressed, let button = PhysicalButton(rawValue: cgButton + 1) else { return }
        lastButton = button
        lastButtonTime = now
    }
}
/// 操作テストの送信結果。OSによる受信と画面上の効果はUIが別に観測する。
public enum ActionSelfTestResult: Equatable, Sendable {
    case executed(action: Action, profile: String, posted: Int, failed: Int)
    case refused(String)
    case unsupported(Action)
    case cancelled
    case releaseFailed([UInt16])
}

@MainActor public protocol EngineControlling: AnyObject {
    var state: EngineState { get }
    func start() async
    func stop()
    func apply(_ settings: AppSettings)
    func diagnostics() -> DiagnosticsSnapshot
    var onRadialMenuRequest: ((RadialMenuID, CGPoint) -> Void)? { get set }
    func radialMenuDidSelect(_ item: RadialItem?)
    func runActionSelfTest(button: PhysicalButton, isTargetReady: @escaping @MainActor () -> Bool) async -> ActionSelfTestResult
}

public extension EngineControlling {
    /// 未対応の実装と既存のモックでは、勝手にキーを送らない。
    func runActionSelfTest(button: PhysicalButton, isTargetReady: @escaping @MainActor () -> Bool) async -> ActionSelfTestResult {
        .refused("このエンジンは操作テストに対応していません。")
    }
}

public enum ShortcutName {
    /// キー入力の内容を保存せず、設定したキーコードの表示名だけを組み立てる。
    public static func describe(code: UInt16, flags: UInt64) -> String {
        let names: [UInt16: String] = [0:"A",1:"S",2:"D",3:"F",4:"H",5:"G",6:"Z",7:"X",8:"C",9:"V",11:"B",12:"Q",13:"W",14:"E",15:"R",16:"Y",17:"T",18:"1",19:"2",20:"3",21:"4",22:"6",23:"5",24:"=",25:"9",26:"7",27:"−",28:"8",29:"0",30:"]",31:"O",32:"U",33:"[",34:"I",35:"P",36:"↩",37:"L",38:"J",39:"'",40:"K",41:";",42:"\\",43:",",44:"/",45:"N",46:"M",47:".",48:"⇥",49:"Space",50:"`",51:"⌫",53:"Esc",123:"←",124:"→",125:"↓",126:"↑"]
        var result = ""
        for (bit, label) in [(18,"⌃"),(19,"⌥"),(17,"⇧"),(20,"⌘")] where flags & (1 << bit) != 0 { result += label }
        return result + (names[code] ?? L10n.text("キー\(code)"))
    }
}
