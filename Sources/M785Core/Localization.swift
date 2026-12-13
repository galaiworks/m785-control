import Foundation

/// アプリが対応する8言語。選択肢自身は各言語の名前で表示する。
public enum AppLanguage: String, CaseIterable, Sendable, Identifiable {
    case ja, en, zhHans = "zh-Hans", ko, es, fr, de, pt
    public var id: String { rawValue }
    public var nativeName: String {
        switch self {
        case .ja: "日本語"
        case .en: "English"
        case .zhHans: "简体中文"
        case .ko: "한국어"
        case .es: "Español"
        case .fr: "Français"
        case .de: "Deutsch"
        case .pt: "Português (Brasil)"
        }
    }
}

/// 表示テンプレートと生の引数を分離し、引数に含まれる文字を再翻訳しない。
public struct L10nMessage: ExpressibleByStringInterpolation, Sendable {
    let key: String
    let args: [String]

    public init(key: String, args: [String] = []) {
        self.key = key
        self.args = args
    }
    public init(stringLiteral value: String) {
        self.init(key: value)
    }
    public init(stringInterpolation: StringInterpolation) {
        self.init(key: stringInterpolation.key, args: stringInterpolation.args)
    }

    /// Swiftの補間を、翻訳側で順序を入れ替えられる番号付き引数へ変換する。
    public struct StringInterpolation: StringInterpolationProtocol {
        var key = ""
        var args: [String] = []
        public init(literalCapacity: Int, interpolationCount: Int) {
            key.reserveCapacity(literalCapacity)
            args.reserveCapacity(interpolationCount)
        }
        public mutating func appendLiteral(_ literal: String) { key += literal }
        public mutating func appendInterpolation<T>(_ value: T) {
            key += "{\(args.count)}"
            args.append(String(describing: value))
        }
    }
}

/// OSやマウスの設定とは別の、アプリ固有の表示言語だけを保存する。
public struct LanguagePreference {
    public static let defaultsKey = "M785Control.uiLanguage"
    private let defaults: UserDefaults
    public init(defaults: UserDefaults = .standard) { self.defaults = defaults }
    public func load() -> AppLanguage {
        defaults.string(forKey: Self.defaultsKey).flatMap(AppLanguage.init(rawValue:)) ?? .ja
    }
    public func save(_ language: AppLanguage) {
        defaults.set(language.rawValue, forKey: Self.defaultsKey)
    }
}

/// 起動時に資源を読み、以後はメモリ内の表だけを使う表示専用サービス。
public enum L10n {
    private static let state = LocalizationState()
    // 複数のテストターゲットが共有状態を変更する検証を直列化する。
    static let testLock = NSRecursiveLock()
    public static var language: AppLanguage {
        state.lock.lock()
        defer { state.lock.unlock() }
        return state.language
    }
    public static func setLanguage(_ language: AppLanguage) {
        state.lock.lock()
        state.language = language
        state.lock.unlock()
    }
    public static func text(_ message: L10nMessage) -> String {
        state.lock.lock()
        let template = state.catalogs[state.language]?[message.key]
            ?? state.catalogs[.ja]?[message.key] ?? message.key
        state.lock.unlock()
        return render(template, args: message.args)
    }

    /// テンプレートだけを一度走査し、挿入したユーザー文字列を再走査しない。
    static func render(_ template: String, args: [String]) -> String {
        var result = ""
        result.reserveCapacity(template.count)
        var index = template.startIndex
        while index < template.endIndex {
            if template[index] == "{", let close = template[index...].firstIndex(of: "}"),
               let number = CatalogFiles.placeholderIndex(template[template.index(after: index)..<close]), args.indices.contains(number) {
                result += args[number]
                index = template.index(after: close)
            } else {
                result.append(template[index])
                index = template.index(after: index)
            }
        }
        return result
    }

    // 資源とfallbackを、実ユーザーの表示設定に触れず独立テストするための内部境界。
    static var catalogDirectory: URL? { state.directory }
    static func catalogsForTesting() -> [AppLanguage: [String: String]] {
        state.lock.lock()
        defer { state.lock.unlock() }
        return state.catalogs
    }
    static func replaceCatalogsForTesting(_ values: [AppLanguage: [String: String]]) {
        state.lock.lock()
        state.catalogs = CatalogFiles.validated(values)
        state.lock.unlock()
    }
    static func loadCatalogsForTesting(at directory: URL) -> [AppLanguage: [String: String]] {
        CatalogFiles.load(at: directory)
    }
    static func loadCatalogsForTesting(in directories: [URL]) -> [AppLanguage: [String: String]] {
        CatalogFiles.load(in: directories)
    }
}

/// 言語とカタログの共有参照は全て同じlockで保護する。event tapからは呼ばない。
private final class LocalizationState: @unchecked Sendable {
    let lock = NSLock()
    var language: AppLanguage = .ja
    var catalogs: [AppLanguage: [String: String]]
    let directory: URL?
    init() {
        let directories = CatalogFiles.findDirectories()
        directory = directories.first
        catalogs = CatalogFiles.load(in: directories)
    }
}

private final class LocalizationBundleToken: NSObject {}

/// 不在時に例外終了する生成アクセサーを使わず、同梱資源を安全に探す。
private enum CatalogFiles {
    /// 翻訳内の引数番号は生成元と同じASCIIの標準表記だけを認める。
    static func placeholderIndex(_ token: Substring) -> Int? {
        guard !token.isEmpty, token.utf8.allSatisfy({ (48...57).contains($0) }),
              let number = Int(token), String(number) == token else { return nil }
        return number
    }
    static func findDirectories() -> [URL] {
        let manager = FileManager.default
        func containsCatalog(_ url: URL) -> Bool {
            AppLanguage.allCases.contains {
                catalogCandidates($0, in: url).contains { manager.fileExists(atPath: $0.path) }
            }
        }
        var directories: [URL] = []
        func remember(_ url: URL) {
            if containsCatalog(url), !directories.contains(url) { directories.append(url) }
        }
        if let resources = Bundle.main.resourceURL { remember(resources) }
        let bundleName = "M785Control_M785Core.bundle"
        let bases = [Bundle.main.resourceURL, Bundle.main.bundleURL,
                     Bundle.main.executableURL?.deletingLastPathComponent(),
                     Bundle(for: LocalizationBundleToken.self).bundleURL].compactMap { $0 }
        for base in bases {
            var ancestor = base
            for _ in 0..<6 {
                let candidate = ancestor.appendingPathComponent(bundleName)
                let roots = [Bundle(url: candidate)?.resourceURL, candidate,
                             candidate.appendingPathComponent("Contents/Resources")].compactMap { $0 }
                for root in roots { remember(root) }
                let parent = ancestor.deletingLastPathComponent()
                if parent == ancestor { break }
                ancestor = parent
            }
        }
        return directories
    }

    /// mainの有効なキーを優先し、破損や部分欠落だけを下位bundleで補う。
    static func load(in directories: [URL]) -> [AppLanguage: [String: String]] {
        var result: [AppLanguage: [String: String]] = [:]
        for directory in directories {
            for (language, table) in load(at: directory) {
                result[language, default: [:]].merge(table) { preferred, _ in preferred }
            }
        }
        return result
    }

    /// SwiftPMが小文字化する地域名も、大小文字を区別するディスク上で読み込む。
    static func catalogCandidates(_ language: AppLanguage, in directory: URL) -> [URL] {
        [language.rawValue, language.rawValue.lowercased()].map {
            directory.appendingPathComponent($0 + ".lproj/Localizable.strings")
        }
    }

    /// カタログは固定8ファイル・各1MB以内に限定し、壊れた表はfallbackに任せる。
    static func load(at directory: URL) -> [AppLanguage: [String: String]] {
        var result: [AppLanguage: [String: String]] = [:]
        for language in AppLanguage.allCases {
            guard let file = catalogCandidates(language, in: directory).first(where: { FileManager.default.fileExists(atPath: $0.path) }),
                  let size = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= 1_048_576,
                  let data = try? Data(contentsOf: file),
                  let dictionary = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: String],
                  dictionary.count <= 2_000 else { continue }
            result[language] = dictionary
        }
        return validated(result)
    }

    /// 補間の欠落や重複を含む訳を採用せず、日本語のキーへ戻す。
    static func validated(_ values: [AppLanguage: [String: String]]) -> [AppLanguage: [String: String]] {
        var result: [AppLanguage: [String: String]] = [:]
        for (language, table) in values {
            result[language] = table.filter { key, value in
                guard !key.isEmpty, !value.isEmpty, key.utf8.count <= 8_192, value.utf8.count <= 8_192,
                      let expected = placeholders(key), let actual = placeholders(value), expected == actual else { return false }
                return language != .ja || key == value
            }
        }
        return result
    }

    /// 有効な番号付き引数だけを認め、生の波括弧は拒否する。
    static func placeholders(_ text: String) -> [Int: Int]? {
        var result: [Int: Int] = [:]
        var index = text.startIndex
        while index < text.endIndex {
            if text[index] == "{" {
                guard let close = text[index...].firstIndex(of: "}"),
                      let number = placeholderIndex(text[text.index(after: index)..<close]) else { return nil }
                result[number, default: 0] += 1
                index = text.index(after: close)
            } else {
                if text[index] == "}" { return nil }
                index = text.index(after: index)
            }
        }
        return result
    }
}
