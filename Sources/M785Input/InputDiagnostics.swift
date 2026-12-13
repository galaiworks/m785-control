import Foundation
import M785Core

/// tap内では翻訳せず、生の値だけを上限付きキューへ渡すための内部ペイロード。
enum InputDiagnosticMessage: Sendable {
    case message(L10nMessage)
    case started(Bool)
    case devices(Int)
    case button(Int)
    case sideButton(button: Int, front: String?, profile: String, isCanonicalGlobal: Bool, action: Action, repeated: Bool)
    case key(code: UInt16, flags: UInt64, down: Bool)
    case keyPostFailed(code: UInt16, flags: UInt64, down: Bool)
    case selfTest(posted: Int, failed: Int)

    /// diagnostics()からのみ呼び、メイン側で表示文字列を確定する。
    func render() -> String {
        switch self {
        case let .message(message): return L10n.text(message)
        case let .started(enabled):
            return enabled ? L10n.text("対象機器だけの操作設定を開始しました。")
                : L10n.text("設定を変更せず、対象機器の入力を確認しています。")
        case let .devices(count):
            return count == 0 ? L10n.text("M785DRが切断されました。") : L10n.text("M785DRを\(count)台認識しました。")
        case let .button(number): return L10n.text("ボタン\(number)の押下を検出しました。")
        case let .sideButton(button, front, profile, isCanonicalGlobal, action, repeated):
            let frontName = front ?? L10n.text("確認不可")
            let repeatName = repeated ? L10n.text("あり") : L10n.text("なし")
            let profileName = isCanonicalGlobal ? L10n.text(.init(key: profile)) : profile
            return L10n.text("ボタン\(button): 前面=\(frontName) / 設定=\(profileName) / 操作=\(action.title) / 反復=\(repeatName)")
        case let .key(code, flags, down):
            let phase = down ? L10n.text("押下") : L10n.text("解放")
            return L10n.text("\(ShortcutName.describe(code: code, flags: flags))の\(phase)を入力キューへ送信要求しました。")
        case let .keyPostFailed(code, flags, down):
            let phase = down ? L10n.text("押下") : L10n.text("解放")
            return L10n.text("\(ShortcutName.describe(code: code, flags: flags))の\(phase)イベントを生成できませんでした。")
        case let .selfTest(posted, failed):
            return L10n.text("操作テストの送信要求: \(posted)件、生成失敗: \(failed)件")
        }
    }
}

/// メインrun loop専用の事前確保した200件リング。tap中にlock/翻訳/IOを呼ばない。
@MainActor
struct DeferredDiagnosticsBuffer {
    private struct Entry {
        let id: UUID
        let time: Date
        let source: DiagnosticEvent.Source
        let message: InputDiagnosticMessage
    }
    private var entries: [Entry?] = Array(repeating: nil, count: SettingsLimits.maxRecentDiagnostics)
    private var head = 0
    private(set) var count = 0
    private(set) var discardedCount = 0

    /// 発生時刻を保ち、満杯の場合は最古の診断だけを破棄する。
    mutating func append(_ source: DiagnosticEvent.Source, _ message: InputDiagnosticMessage, at time: Date = Date()) {
        if count == entries.count {
            entries[head] = nil
            head = (head + 1) % entries.count
            count -= 1
            discardedCount += 1
        }
        entries[(head + count) % entries.count] = Entry(id: UUID(), time: time, source: source, message: message)
        count += 1
    }

    /// event tapの外で順に翻訳し、以後変化しないStringの履歴へ移す。
    mutating func drain() -> [DiagnosticEvent] {
        var result: [DiagnosticEvent] = []
        result.reserveCapacity(count)
        while count > 0 {
            if let entry = entries[head] {
                result.append(.init(id: entry.id, time: entry.time, source: entry.source, summary: entry.message.render()))
            }
            entries[head] = nil
            head = (head + 1) % entries.count
            count -= 1
        }
        return result
    }
}
