import Foundation
import XCTest
@testable import M785Core

final class LocalizationTests: XCTestCase {
    func testResourcePriorityFillsMissingAndCorruptMainEntriesFromBundle() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let main = root.appendingPathComponent("main"), bundle = root.appendingPathComponent("bundle")
        func write(_ directory: URL, _ language: String, _ table: [String: String]) throws {
            let folder = directory.appendingPathComponent(language + ".lproj")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try PropertyListSerialization.data(fromPropertyList: table, format: .xml, options: 0)
                .write(to: folder.appendingPathComponent("Localizable.strings"))
        }
        try write(main, "ja", ["戻る": "戻る", "進む": "進む"])
        try write(main, "en", ["戻る": "Main back", "進む": "Invalid {0}"])
        try write(bundle, "en", ["戻る": "Bundle back", "進む": "Bundle forward"])
        try write(main, "ko", [:])
        try Data("broken".utf8).write(to: main.appendingPathComponent("ko.lproj/Localizable.strings"))
        try write(bundle, "ko", ["戻る": "뒤로"])
        try write(bundle, "zh-hans", ["戻る": "返回"])
        let tables = L10n.loadCatalogsForTesting(in: [main, bundle])
        XCTAssertEqual(tables[.en]?["戻る"], "Main back")
        XCTAssertEqual(tables[.en]?["進む"], "Bundle forward")
        XCTAssertEqual(tables[.ko]?["戻る"], "뒤로")
        XCTAssertEqual(tables[.zhHans]?["戻る"], "返回")
        XCTAssertEqual(tables[.ja]?["進む"], "進む")
    }

    override func setUp() {
        super.setUp()
        L10n.testLock.lock()
    }
    override func tearDown() {
        L10n.testLock.unlock()
        super.tearDown()
    }

    func testEightCatalogsContainIdenticalJapaneseSourceKeys() throws {
        let tables = L10n.catalogsForTesting()
        XCTAssertEqual(Set(tables.keys), Set(AppLanguage.allCases))
        let japanese = try XCTUnwrap(tables[.ja])
        XCTAssertGreaterThan(japanese.count, 20)
        XCTAssertTrue(japanese.allSatisfy { $0.key == $0.value })
        for language in AppLanguage.allCases {
            XCTAssertEqual(Set(tables[language, default: [:]].keys), Set(japanese.keys), language.rawValue)
        }
    }

    func testBackActionIsTranslatedInAllEightLanguages() {
        let previous = L10n.language
        defer { L10n.setLanguage(previous) }
        let expected: [AppLanguage: String] = [.ja: "戻る", .en: "Back", .zhHans: "返回", .ko: "뒤로",
                                             .es: "Atrás", .fr: "Retour", .de: "Zurück", .pt: "Voltar"]
        for language in AppLanguage.allCases {
            L10n.setLanguage(language)
            XCTAssertEqual(L10n.text("戻る"), expected[language], language.rawValue)
        }
    }

    func testInterpolationKeepsArgumentsVerbatimAndNeverReexpandsThem() {
        let original = L10n.catalogsForTesting()
        let language = L10n.language
        defer { L10n.replaceCatalogsForTesting(original); L10n.setLanguage(language) }
        L10n.replaceCatalogsForTesting([.ja: ["{0}と{1}": "{0}と{1}"], .en: ["{0}と{1}": "{1} / {0}"]])
        L10n.setLanguage(.en)
        let userValue = "{1}"
        XCTAssertEqual(L10n.text("\(userValue)と\("B")"), "B / {1}")
        XCTAssertEqual(L10n.render("{8} / {0}", args: ["data"]), "{8} / data")
        let message: L10nMessage = "ボタン\(4):\("戻る")"
        XCTAssertEqual(message.key, "ボタン{0}:{1}")
        XCTAssertEqual(message.args, ["4", "戻る"])
    }

    func testInvalidTranslationFallsBackWithoutChangingUserContent() {
        let original = L10n.catalogsForTesting()
        let language = L10n.language
        defer { L10n.replaceCatalogsForTesting(original); L10n.setLanguage(language) }
        L10n.replaceCatalogsForTesting([.ja: ["原文{0}": "原文{0}"],
                                       .en: ["原文{0}": "Wrong {1}", "生{波括弧}": "Bad"]])
        L10n.setLanguage(.en)
        XCTAssertEqual(L10n.text("原文\("自分のアプリ")"), "原文自分のアプリ")
        XCTAssertEqual(L10n.text("未登録\("{0}")"), "未登録{0}")
        L10n.replaceCatalogsForTesting([.ja: ["原文{0}": "原文{0}"], .en: ["原文{0}": "Wrong {+0}"]])
        XCTAssertEqual(L10n.text("原文\("value")"), "原文value")
    }

    func testLanguagePreferencePersistsSeparatelyFromRuntimeState() throws {
        let name = "M785LanguageTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let preference = LanguagePreference(defaults: defaults)
        let original = L10n.language
        defer { L10n.setLanguage(original) }
        XCTAssertEqual(preference.load(), .ja)
        defaults.set("unsupported", forKey: LanguagePreference.defaultsKey)
        XCTAssertEqual(preference.load(), .ja)
        L10n.setLanguage(.ja)
        for language in AppLanguage.allCases {
            preference.save(language)
            XCTAssertEqual(LanguagePreference(defaults: defaults).load(), language)
            XCTAssertEqual(L10n.language, .ja)
        }
    }

    func testMissingAndCorruptResourceTablesRemainSafe() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root.appendingPathComponent("ja.lproj"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("en.lproj"), withIntermediateDirectories: true)
        let data = try PropertyListSerialization.data(fromPropertyList: ["基本": "基本"], format: .xml, options: 0)
        try data.write(to: root.appendingPathComponent("ja.lproj/Localizable.strings"))
        try Data("not a property list".utf8).write(to: root.appendingPathComponent("en.lproj/Localizable.strings"))
        let tables = L10n.loadCatalogsForTesting(at: root)
        XCTAssertEqual(tables[.ja]?["基本"], "基本")
        XCTAssertNil(tables[.en])
        XCTAssertTrue(L10n.loadCatalogsForTesting(at: root.appendingPathComponent("absent")).isEmpty)
    }
}
