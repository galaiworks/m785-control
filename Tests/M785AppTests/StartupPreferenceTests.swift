import Foundation
import XCTest
@testable import M785App

final class StartupPreferenceTests: XCTestCase {
    /// 起動復元の同意はマウス設定やOSのログイン項目状態と別のキーへ保存する。
    func testRestorePreferenceDefaultsToOffAndPersistsIndependently() throws {
        let suite = "M785StartupPreferenceTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let preference = StartupPreference(defaults: defaults)
        XCTAssertFalse(preference.load())
        preference.save(true)
        XCTAssertTrue(StartupPreference(defaults: defaults).load())
        preference.save(false)
        XCTAssertFalse(StartupPreference(defaults: defaults).load())
        XCTAssertEqual(Set(defaults.persistentDomain(forName: suite)?.keys ?? Dictionary<String, Any>().keys), [StartupPreference.restoreKey])
    }
}
