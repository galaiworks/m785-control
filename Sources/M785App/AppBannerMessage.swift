import Foundation
import M785Core

/// 画面バナーに表示する内部メッセージ表現（表示時に現在の表示言語で文言を解決する）
enum AppBannerMessage {
    /// ローカライズ文言をそのまま保持する通常メッセージ
    case message(L10nMessage)
    /// 生エラーを保持し、表示時に理由を解決して接頭辞へ埋め込む失敗メッセージ
    case failure(prefix: String, error: NSError)

    /// 現在の表示言語に応じてバナー表示用テキストを解決して返す
    var text: String {
        switch self {
        case .message(let message):
            return L10n.text(message)
        case .failure(let prefix, let error):
            let reason: String
            if error.domain == "M785Control.Settings",
               let key = error.userInfo["M785Control.localizationKey"] as? String {
                reason = L10n.text(.init(key: key, args: error.userInfo["M785Control.localizationArgs"] as? [String] ?? []))
            } else {
                reason = error.localizedDescription
            }
            return L10n.text(.init(key: prefix, args: [reason]))
        }
    }
}
