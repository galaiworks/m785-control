import AppKit
import CoreGraphics
import XCTest
import M785Core
@testable import M785App

@MainActor private final class VerificationReference { weak var value: ActionVerificationWindowController? }

final class ActionVerificationTests: XCTestCase {
    @MainActor private func ownedEvent(code: UInt16, characters: String? = nil, flags: CGEventFlags = .maskCommand) throws -> NSEvent {
        let raw = try XCTUnwrap(CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: true))
        raw.flags = flags
        raw.setIntegerValueField(.eventSourceUserData, value: 0x4d373835434f4e54)
        if let characters {
            let units = Array(characters.utf16)
            units.withUnsafeBufferPointer { buffer in
                if let base = buffer.baseAddress { raw.keyboardSetUnicodeString(stringLength: buffer.count, unicodeString: base) }
            }
        }
        return try XCTUnwrap(NSEvent(cgEvent: raw))
    }

    @MainActor func testWrongCharactersDoNotPassBackOrClose() async throws {
        _ = NSApplication.shared
        let controller = ActionVerificationWindowController(run: { _, _ in .cancelled })
        for (code, characters): (UInt16, String) in [(33, "@"), (13, "s")] {
            let event = try ownedEvent(code: code, characters: characters)
            XCTAssertEqual(event.charactersIgnoringModifiers, characters)
            XCTAssertFalse(controller.handleEquivalent(event))
        }
        controller.invalidate()
    }

    @MainActor func testExtraModifierDoesNotPassCommandEquivalent() async throws {
        _ = NSApplication.shared
        let controller = ActionVerificationWindowController(run: { _, _ in .cancelled })
        let event = try ownedEvent(code: 33, flags: [.maskCommand, .maskControl])
        XCTAssertFalse(controller.handleEquivalent(event))
        controller.invalidate()
    }

    @MainActor func testReceivedPlaceholderTextIsNeverReinterpretedAsFormat() async throws {
        _ = NSApplication.shared
        let controller = ActionVerificationWindowController(run: { _, _ in .cancelled })
        controller.currentButton = .b4
        let event = try ownedEvent(code: 33, characters: "{3}")
        XCTAssertEqual(event.charactersIgnoringModifiers, "{3}")
        controller.observe(event)
        XCTAssertTrue(controller.log.last?.contains("{3}") == true)
        controller.invalidate()
    }

    /// テストでは表示せず、通常キーを読まない受信ガードを検査する。
    @MainActor func testForeignEventsCannotChangeResults() async throws {
        _ = NSApplication.shared
        let controller = ActionVerificationWindowController(run: { _, _ in .cancelled })
        controller.currentButton = .b4
        let raw = try XCTUnwrap(CGEvent(keyboardEventSource: nil, virtualKey: 33, keyDown: true))
        raw.flags = .maskCommand
        let event = try XCTUnwrap(NSEvent(cgEvent: raw))
        controller.observe(event)
        XCTAssertFalse(controller.handleEquivalent(event))
        XCTAssertFalse(controller.sawBack)
        XCTAssertEqual(controller.page, "B")
        XCTAssertTrue(controller.log.isEmpty)
        controller.invalidate()
    }

    @MainActor func testOwnedBackRequiresTheNativeEquivalentPathToChangePage() async throws {
        _ = NSApplication.shared
        let controller = ActionVerificationWindowController(run: { _, _ in .cancelled })
        controller.currentButton = .b4
        let raw = try XCTUnwrap(CGEvent(keyboardEventSource: nil, virtualKey: 33, keyDown: true))
        raw.flags = .maskCommand
        raw.setIntegerValueField(.eventSourceUserData, value: 0x4d373835434f4e54)
        let event = try XCTUnwrap(NSEvent(cgEvent: raw))
        controller.observe(event)
        XCTAssertEqual(controller.page, "B")
        XCTAssertTrue(controller.handleEquivalent(event))
        XCTAssertEqual(controller.page, "A")
        controller.invalidate()
    }

    @MainActor func testObserverRetainsLatestTwentyRatherThanFirstTwenty() async throws {
        _ = NSApplication.shared
        let controller = ActionVerificationWindowController(run: { _, _ in .cancelled })
        controller.currentButton = .b4
        var earlierLast = ""
        for code: UInt16 in 0..<30 {
            let raw = try XCTUnwrap(CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: true))
            raw.setIntegerValueField(.eventSourceUserData, value: 0x4d373835434f4e54)
            controller.observe(try XCTUnwrap(NSEvent(cgEvent: raw)))
            if code == 19 { earlierLast = controller.log.last ?? "" }
        }
        XCTAssertEqual(controller.log.count, 20)
        XCTAssertNotEqual(controller.log.last, earlierLast)
        controller.invalidate()
    }

    /// 投稿件数だけでは合格せず、2秒で未受信を返す。
    @MainActor func testNoReceiptTimesOutWithoutManufacturingSuccess() async {
        _ = NSApplication.shared
        let controller = ActionVerificationWindowController(run: { _, _ in
            .executed(action: .systemAction(.back), profile: "test", posted: 4, failed: 0)
        })
        controller.runTest(.b4)
        let running = controller.testTask
        await running?.value
        XCTAssertFalse(controller.busy)
        XCTAssertFalse(controller.sawBack)
        XCTAssertEqual(controller.summary, L10n.text("戻る操作の受信を確認できませんでした（未受信）。"))
        controller.invalidate()
    }

    /// 受信後の手動閉鎖や不可視状態を、合成CmdWによる閉鎖にしない。
    @MainActor func testManualCloseCannotManufactureSyntheticCloseSuccess() async throws {
        _ = NSApplication.shared
        let reference = VerificationReference()
        let raw = try XCTUnwrap(CGEvent(keyboardEventSource: nil, virtualKey: 13, keyDown: true))
        raw.flags = .maskCommand
        raw.setIntegerValueField(.eventSourceUserData, value: 0x4d373835434f4e54)
        let event = try XCTUnwrap(NSEvent(cgEvent: raw))
        let controller = ActionVerificationWindowController(run: { _, _ in
            reference.value?.observe(event)
            reference.value?.windowWillClose(.init(name: NSWindow.willCloseNotification, object: reference.value?.window))
            return .executed(action: .keyCombo(keyCode: 13, modifiers: 1 << 20), profile: "test", posted: 4, failed: 0)
        })
        reference.value = controller
        controller.runTest(.b5)
        let running = controller.testTask
        await running?.value
        XCTAssertEqual(controller.summary, L10n.text("閉じる操作の受信を確認できませんでした（未受信）。"))
        controller.invalidate()
    }

    /// 戻るの割当先が5へ変わっても、実際の受信とページ遷移で判定する。
    @MainActor func testBackAssignedToButtonFiveUsesActualAction() async throws {
        _ = NSApplication.shared
        let reference = VerificationReference()
        let event = try ownedEvent(code: 33)
        let controller = ActionVerificationWindowController(run: { _, _ in
            reference.value?.observe(event)
            _ = reference.value?.handleEquivalent(event)
            return .executed(action: .systemAction(.back), profile: "test", posted: 4, failed: 0)
        })
        reference.value = controller
        controller.page = "A"
        controller.runTest(.b5)
        XCTAssertEqual(controller.page, "B")
        await controller.testTask?.value
        XCTAssertEqual(controller.page, "A")
        XCTAssertEqual(controller.summary, L10n.text("自己確認ウィンドウで戻る操作の受信を確認しました。"))
        controller.invalidate()
    }

    /// ボタン3へ戻るを割り当てた結果を、ウィンドウ一覧の目視対象に取り違えない。
    @MainActor func testBackShortcutOnButtonThreeIsNotAssumedMissionControl() async throws {
        _ = NSApplication.shared
        let reference = VerificationReference()
        let event = try ownedEvent(code: 33)
        let controller = ActionVerificationWindowController(run: { _, _ in
            reference.value?.observe(event)
            _ = reference.value?.handleEquivalent(event)
            return .executed(action: .keyCombo(keyCode: 33, modifiers: 1 << 20), profile: "test", posted: 4, failed: 0)
        })
        reference.value = controller
        controller.runTest(.b3)
        await controller.testTask?.value
        XCTAssertEqual(controller.summary, L10n.text("自己確認ウィンドウで戻る操作の受信を確認しました。"))
        controller.invalidate()
    }

    /// ボタン4のCmdWも、実際の閉鎖を確認するまでは閉じる未受信と表示する。
    @MainActor func testCloseAssignedToButtonFourRequiresActualClosure() async {
        _ = NSApplication.shared
        let controller = ActionVerificationWindowController(run: { _, _ in
            .executed(action: .keyCombo(keyCode: 13, modifiers: 1 << 20), profile: "test", posted: 4, failed: 0)
        })
        controller.runTest(.b4)
        await controller.testTask?.value
        XCTAssertEqual(controller.summary, L10n.text("閉じる操作の受信を確認できませんでした（未受信）。"))
        XCTAssertFalse(controller.confirmedClose)
        controller.invalidate()
    }

    /// ボタン3でも、何もしない割当をMission Controlとして成功案内しない。
    @MainActor func testNoActionOnButtonThreeIsNotAssumedMissionControl() async {
        _ = NSApplication.shared
        let controller = ActionVerificationWindowController(run: { _, _ in
            .executed(action: .none, profile: "test", posted: 0, failed: 0)
        })
        controller.runTest(.b3)
        await controller.testTask?.value
        XCTAssertEqual(controller.summary, L10n.text(.init(
            key: "自己確認に未対応のアクションです: {0}", args: [Action.none.title]
        )))
        controller.invalidate()
    }

    /// 戻るの実行結果に、閉じるの受信だけがあっても成功にしない。
    @MainActor func testReceivedCloseCannotPassBackAction() async throws {
        _ = NSApplication.shared
        let reference = VerificationReference()
        let event = try ownedEvent(code: 13)
        let controller = ActionVerificationWindowController(run: { _, _ in
            reference.value?.observe(event)
            _ = reference.value?.handleEquivalent(event)
            return .executed(action: .systemAction(.back), profile: "test", posted: 4, failed: 0)
        })
        reference.value = controller
        controller.runTest(.b5)
        await controller.testTask?.value
        XCTAssertEqual(controller.page, "B")
        XCTAssertEqual(controller.summary, L10n.text("戻る操作の受信を確認できませんでした（未受信）。"))
        controller.invalidate()
    }
}
