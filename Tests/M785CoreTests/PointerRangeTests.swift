import XCTest
@testable import M785Core

final class PointerRangeTests: XCTestCase {
    func testOldSavedUpperValuesMigrateWithoutChangingOtherSettings() throws {
        var original = AppSettings.defaults
        original.enabled = true
        original.profiles[0].pointer.speed = 4
        original.profiles[0].scroll.speed = 3
        let migrated = PointerRangeMigration.loadedSettings(original)
        var expected = original; expected.profiles[0].pointer.speed = 2
        XCTAssertEqual(migrated, expected)
        XCTAssertNoThrow(try SettingsValidator.validate(migrated))
        original.profiles[0].pointer.speed = 5
        XCTAssertThrowsError(try SettingsValidator.validate(PointerRangeMigration.loadedSettings(original)))
    }
    /// ポインターだけ0.10〜2.00とし、スクロール3.00を巻き込まない。
    func testPointerRangeAcceptsEndpointsAndKeepsScrollRange() throws {
        for speed in [0.10, 0.25, 1.00, 2.00] {
            var settings = AppSettings.defaults
            settings.profiles[0].pointer.speed = speed
            settings.profiles[0].scroll.speed = 3.00
            XCTAssertNoThrow(try SettingsValidator.validate(settings))
        }
    }
    func testPointerRangeRejectsOutsideAndNonFiniteValues() {
        for speed in [0.09, 2.05, 4.0, Double.nan, Double.infinity] {
            var settings = AppSettings.defaults; settings.profiles[0].pointer.speed = speed
            XCTAssertThrowsError(try SettingsValidator.validate(settings))
        }
    }
}
