import Foundation
import M785Core
import SwiftUI

/// アプリ内の表示言語を切り替えるための設定ビュー。
struct LanguageSettingsView: View {
    @ObservedObject var model: AppModel

    /// 表示言語の説明と選択用メニューをカード形式で描画する。
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(L10n.text("表示言語"))
                        .font(.headline)

                    Text(L10n.text("アプリ内の表示言語を変更します。マウスの割り当ては変わりません。"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer()

                Picker(
                    L10n.text("表示言語"),
                    selection: Binding(
                        get: { model.language },
                        set: { model.setLanguage($0) }
                    )
                ) {
                    ForEach(AppLanguage.allCases) { language in
                        Text(language.nativeName)
                            .tag(language)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .frame(width: 220)
            }
        }
        .m785Card()
    }
}

/// 既定のプロファイル名およびメニュー項目名のみを表示時にローカライズするヘルパー（保存値は変更しない）
internal enum LocalizedUserNames {
    /// 既定の全体プロファイル名（保存スキーマ上の正規名）
    static let canonicalGlobalName: String = AppSettings().profiles[0].name

    /// 既定ラジアルメニューに含まれる項目タイトルの集合
    static let defaultMenuTitles: Set<String> = Set(
        AppSettings.defaults.menus.flatMap { $0.items.map(\.title) }
    )

    /// プロファイルの表示名を返す（既定の全体プロファイル名のみ翻訳し、ユーザー定義名はそのまま返す）
    static func profile(_ profile: Profile) -> String {
        guard profile.bundleID == nil, profile.name == canonicalGlobalName else {
            return profile.name
        }
        return L10n.text(.init(key: profile.name))
    }

    /// ラジアルメニュー項目の表示名を返す（既定項目のみ翻訳し、ユーザー編集済み名はそのまま返す）
    static func menuItem(_ item: RadialItem) -> String {
        guard defaultMenuTitles.contains(item.title) else {
            return item.title
        }
        return L10n.text(.init(key: item.title))
    }
}
