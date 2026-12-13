import XCTest
import CoreGraphics
import M785Core
@testable import M785Input

final class KeyboardButtonTests: XCTestCase {
    func testObservedSideKeysNormalizeOnlyAfterTargetDecision() throws {
        for (code, expected) in [(UInt16(123), PhysicalButton.b4), (124, .b5)] {
            for down in [true, false] {
                let event = try XCTUnwrap(CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down))
                let kind: CGEventType = down ? .keyDown : .keyUp
                let decoded = try XCTUnwrap(KeyboardButtonInput.decode(kind, event: event, decision: .handle))
                XCTAssertEqual(decoded.button, expected)
                XCTAssertEqual(decoded.pressed, down)
                for reason in [PassReason.unknownSender, .senderUnavailable, .senderZero, .noTargetDevice, .selfGenerated] {
                    XCTAssertNil(KeyboardButtonInput.decode(kind, event: event, decision: .passThrough(reason)))
                }
                event.setIntegerValueField(.eventSourceUserData, value: SyntheticEvent.marker)
                XCTAssertNil(KeyboardButtonInput.decode(kind, event: event, decision: .handle))
            }
        }
        let unrelated = try XCTUnwrap(CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: true))
        XCTAssertNil(KeyboardButtonInput.decode(.keyDown, event: unrelated, decision: .handle))
        XCTAssertNil(KeyboardButtonInput.decode(.flagsChanged, event: unrelated, decision: .handle))
    }

    func testNativeOperationPreservesShortcutModifiersWithoutMutatingInput() throws {
        let event = try XCTUnwrap(CGEvent(keyboardEventSource: nil, virtualKey: 123, keyDown: true))
        event.flags = [.maskCommand, .maskControl, .maskNonCoalesced]
        let originalFlags = event.flags
        let decoded = try XCTUnwrap(KeyboardButtonInput.decode(.keyDown, event: event, decision: .handle))
        XCTAssertEqual(decoded.nativeAction, .keyCombo(keyCode: 123, modifiers: (1 << 20) | (1 << 18)))
        XCTAssertEqual(event.flags, originalFlags)
        XCTAssertEqual(event.type, .keyDown)
    }

    func testKeyboardHoldsKeepFirstNativeActionAndRemainDeviceSpecific() {
        var holds = KeyboardButtonHolds()
        let native = Action.keyCombo(keyCode: 123, modifiers: 1 << 20)
        holds.remember(key: "10:4", serviceID: 10, action: .mouseButton(0), native: native)
        holds.remember(key: "10:4", serviceID: 10, action: .mouseButton(1), native: .none)
        holds.remember(key: "20:5", serviceID: 20, action: .mouseButton(1), native: .keyCombo(keyCode: 124, modifiers: 0))
        XCTAssertEqual(holds.mouseDragAction(serviceID: 10), .mouseButton(0))
        XCTAssertEqual(holds.mouseDragAction(serviceID: 20), .mouseButton(1))
        XCTAssertNil(holds.mouseDragAction(serviceID: 30))
        XCTAssertEqual(holds.release(key: "10:4"), native)
        XCTAssertNil(holds.release(key: "10:4"))
        XCTAssertFalse(holds.isEmpty)
        holds.clear()
        XCTAssertTrue(holds.isEmpty)
    }

    func testUnknownKeyReleaseRequestsCleanupOnlyWhileConsumedKeyboardButtonIsHeld() {
        var holds = KeyboardButtonHolds()
        XCTAssertFalse(holds.shouldStopOnUnmatchedKeyUp(isSelfGenerated: false))
        holds.remember(key: "10:4", serviceID: 10, action: .passthrough, native: .keyCombo(keyCode: 123, modifiers: 0))
        XCTAssertTrue(holds.isEmpty)
        holds.remember(key: "10:4", serviceID: 10, action: .keyCombo(keyCode: 51, modifiers: 0), native: .keyCombo(keyCode: 123, modifiers: 0))
        XCTAssertTrue(holds.shouldStopOnUnmatchedKeyUp(isSelfGenerated: false))
        XCTAssertFalse(holds.shouldStopOnUnmatchedKeyUp(isSelfGenerated: true))
        XCTAssertFalse(holds.shouldStopOnUnmatchedKeyUp(isSelfGenerated: false, senderIsKnownOtherDevice: true))
        _ = holds.release(key: "10:4")
        XCTAssertFalse(holds.shouldStopOnUnmatchedKeyUp(isSelfGenerated: false))
    }

    func testKeyboardMouseBindingTurnsTargetMotionIntoMatchingDrag() throws {
        var holds = KeyboardButtonHolds()
        holds.remember(key: "10:4", serviceID: 10, action: .mouseButton(0), native: .keyCombo(keyCode: 123, modifiers: 0))
        let event = try XCTUnwrap(CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: .zero, mouseButton: .left))
        let action = try XCTUnwrap(holds.mouseDragAction(serviceID: 10))
        DragTransform.apply(event, action: action)
        XCTAssertEqual(event.type, .leftMouseDragged)
        XCTAssertEqual(event.getIntegerValueField(.mouseEventButtonNumber), 0)
    }
}
