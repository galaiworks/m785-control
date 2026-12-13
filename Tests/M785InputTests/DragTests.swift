import XCTest
import CoreGraphics
import M785Core
@testable import M785Input

final class DragTests: XCTestCase {
    func testRemappedMouseDragMatchesSynthesizedButton() throws {
        let event = try XCTUnwrap(CGEvent(mouseEventSource: nil, mouseType: .leftMouseDragged, mouseCursorPosition: .zero, mouseButton: .left))
        DragTransform.apply(event, action: .mouseButton(1))
        XCTAssertEqual(event.type, .rightMouseDragged)
        XCTAssertEqual(event.getIntegerValueField(.mouseEventButtonNumber), 1)
    }
    func testDisabledButtonDoesNotLeakOriginalDrag() throws {
        let event = try XCTUnwrap(CGEvent(mouseEventSource: nil, mouseType: .leftMouseDragged, mouseCursorPosition: .zero, mouseButton: .left))
        DragTransform.apply(event, action: .none)
        XCTAssertEqual(event.type, .mouseMoved)
    }
}
