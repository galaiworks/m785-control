import Foundation
import XCTest
import M785NativeHID

final class NativePointerParsingTests: XCTestCase {
    /// clientの未知型を、Registryの既定0へ落として許可しない。
    func testPresentUnknownModeDoesNotFallBack() {
        for invalid: AnyObject in [NSString(string: "unknown"), NSNumber(value: 0.5), NSNumber(value: Double.nan)] {
            var mode: Int32 = -7
            XCTAssertEqual(m785_pointer_parse_mode(invalid, NSNumber(value: 0), &mode), 3)
            XCTAssertEqual(mode, -7)
        }
    }
    func testAbsentModeCanUseKnownRegistryValueAndClientHasPriority() {
        var mode: Int32 = -7
        XCTAssertEqual(m785_pointer_parse_mode(nil, NSNumber(value: 0), &mode), 0)
        XCTAssertEqual(mode, 0)
        XCTAssertEqual(m785_pointer_parse_mode(NSNumber(value: true), NSNumber(value: 0), &mode), 0)
        XCTAssertEqual(mode, 1)
        XCTAssertEqual(m785_pointer_parse_mode(NSNumber(value: 0), NSNumber(value: 1), &mode), 0)
        XCTAssertEqual(mode, 0)
    }
    /// Boolはlinear modeでだけ許可し、追従速度indexとして受け入れない。
    func testBooleanAndInvalidNumericIndicesAreRejected() {
        for invalid: AnyObject in [NSNumber(value: true), NSNumber(value: false), NSNumber(value: 0.5), NSString(string: "196608")] {
            var index: Int64 = -7
            XCTAssertEqual(m785_pointer_parse_index(invalid, &index), 3)
            XCTAssertEqual(index, -7)
        }
        var index: Int64 = 0
        XCTAssertEqual(m785_pointer_parse_index(NSNumber(value: 196608), &index), 0)
        XCTAssertEqual(index, 196608)
    }
}
