import Foundation

public enum SettingsValidator {
    /// 設定全体を先に検証し、不正な読込で既存設定が部分更新されることを防ぐ。
    public static func validate(_ settings: AppSettings) throws {
        // 日本語の原文を保持し、バナー表示時に現在の言語へ再解決できるようにする。
        func reject(_ text: String) throws {
            throw NSError(domain: "M785Control.Settings", code: 1, userInfo: [
                NSLocalizedDescriptionKey: L10n.text(.init(key: text)),
                "M785Control.localizationKey": text,
                "M785Control.localizationArgs": [String]()
            ])
        }
        guard settings.schemaVersion == AppSettings.currentSchemaVersion else { try reject("この設定ファイルのバージョンには対応していません。"); return }
        guard (1...SettingsLimits.maxProfiles).contains(settings.profiles.count), settings.profiles.filter({ $0.bundleID == nil }).count == 1 else {
            try reject("共通設定1件を含め、プロファイルは32件まで設定できます。"); return
        }
        guard Set(settings.profiles.map(\.id)).count == settings.profiles.count,
              Set(settings.profiles.compactMap(\.bundleID)).count == settings.profiles.compactMap(\.bundleID).count else {
            try reject("プロファイルが重複しています。"); return
        }
        guard settings.menus.count <= 16, Set(settings.menus.map(\.id)).count == settings.menus.count else { try reject("メニュー数または識別子が不正です。"); return }
        let menuIDs = Set(settings.menus.map(\.id))
        func workload(_ steps: [Step], depth: Int = 1) -> (count: Int, delay: Int) {
            guard depth <= 4 else { return (17, 32001) }
            var count = 0, delay = 0
            for step in steps {
                guard SettingsLimits.delayMsRange.contains(step.delayMs) else { return (17, 32001) }
                if case let .sequence(children) = step.action {
                    let child = workload(children, depth: depth + 1); count += child.count; delay += child.delay
                } else { count += 1 }
                delay += step.delayMs
                if count > 16 || delay > 32000 { return (17, 32001) }
            }
            return (count, delay)
        }
        func action(_ value: Action, depth: Int, inMenu: Bool = false, inSequence: Bool = false, inGesture: Bool = false) throws {
            guard depth <= SettingsLimits.maxNestingDepth else { try reject("操作の入れ子は4階層までです。"); return }
            switch value {
            case .passthrough, .none, .systemAction: break
            case let .keyCombo(code, modifiers):
                let allowed: UInt64 = (1 << 17) | (1 << 18) | (1 << 19) | (1 << 20) | (1 << 23)
                if code > 127 || modifiers & ~allowed != 0 { try reject("ショートカットの設定が不正です。") }
            case let .mouseButton(button): if !(0...7).contains(button) { try reject("マウスボタンは1〜8を指定してください。") }
            case let .launchApp(path):
                if !path.hasPrefix("/") || !path.lowercased().hasSuffix(".app") || path.utf8.count > 4096 {
                    try reject("起動するアプリの絶対パスを指定してください。")
                }
            case let .sequence(steps):
                guard !steps.isEmpty, steps.count <= SettingsLimits.maxSequenceSteps else { try reject("複数操作は1〜16手順です。"); return }
                let work = workload(steps)
                if work.count > 16 || work.delay > 32000 { try reject("複数操作は展開後16操作・合計待ち時間32秒までです。") }
                for step in steps {
                    if !SettingsLimits.delayMsRange.contains(step.delayMs) { try reject("待ち時間は0〜2000ミリ秒です。") }
                    try action(step.action, depth: depth + 1, inMenu: inMenu, inSequence: true, inGesture: inGesture)
                }
            case let .gesture(binding):
                if inSequence || inMenu || inGesture { try reject("ジェスチャーはボタンに直接設定してください。") }
                if !binding.thresholdPx.isFinite || !(5...500).contains(binding.thresholdPx) { try reject("ジェスチャーの距離は5〜500です。") }
                for child in binding.actions.values { try action(child, depth: depth + 1, inMenu: inMenu, inGesture: true) }
            case let .radialMenu(id):
                if inMenu || inSequence || !menuIDs.contains(id) { try reject("メニューの参照または入れ子が不正です。") }
            }
        }
        for profile in settings.profiles {
            guard !profile.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, profile.name.count <= 80,
                  profile.bundleID == nil || !(profile.bundleID?.isEmpty ?? true),
                  profile.scroll.speed.isFinite, (0.25...4).contains(profile.scroll.speed),
                  profile.pointer.speed.isFinite, (0.10...2.0).contains(profile.pointer.speed) else { try reject("プロファイル名または速度の設定が不正です。"); return }
            for value in profile.buttons.values { try action(value, depth: 1) }
        }
        for menu in settings.menus {
            if !SettingsLimits.radialItemsRange.contains(menu.items.count) || Set(menu.items.map(\.id)).count != menu.items.count { try reject("メニューは重複のない2〜8項目です。") }
            for item in menu.items {
                if !(1...24).contains(item.title.count) { try reject("メニューの名前は1〜24文字です。") }
                try action(item.action, depth: 1, inMenu: true)
            }
        }
    }
}
public enum PointerRangeMigration {
    /// 旧版で有効だった2超〜4の保存値だけを新上限へ移し、他の設定は変更しない。
    public static func loadedSettings(_ source: AppSettings) -> AppSettings {
        var result = source
        for index in result.profiles.indices {
            let speed = result.profiles[index].pointer.speed
            if speed.isFinite && speed > 2 && speed <= 4 { result.profiles[index].pointer.speed = 2 }
        }
        return result
    }
}
public enum ProfileResolver {
    /// アプリ固有の指定だけを重ね、未指定ボタンは共通設定を引き継ぐ。
    public static func resolve(settings: AppSettings, bundleID: String?) -> Profile {
        let global = settings.profiles.first(where: { $0.bundleID == nil }) ?? .init(name: "すべてのアプリ")
        guard let bundleID, var specific = settings.profiles.first(where: { $0.bundleID == bundleID }) else { return global }
        specific.buttons = global.buttons.merging(specific.buttons) { _, override in override }
        return specific
    }
}
