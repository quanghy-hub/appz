import AppKit
@testable import AppzHotKey
import Foundation
import Testing

/// Test cho round-trip `AppzShortcut.storageString/displayString -> parse` và lifecycle của
/// `AppzShortcutRecorder` / `AppzShortcutRecorderWindowController` (P0: đóng cửa sổ phải nhả EventTap).
@Suite("AppzShortcut Round-trip & Recorder Lifecycle Tests")
struct AppzShortcutRoundTripTests {
    // MARK: - Round-trip storageString/displayString -> parse

    @Test
    func storageStringRoundTripForEveryKnownToken() {
        #expect(!AppzKeyNameResolver.keyCodesByToken.isEmpty)
        for (token, expectedKeyCode) in AppzKeyNameResolver.keyCodesByToken {
            let parsed = AppzShortcut.parse("command+\(token)")
            #expect(parsed?.keyCode == expectedKeyCode, "token '\(token)' should parse to \(expectedKeyCode)")
            guard let parsed else { continue }
            #expect(AppzShortcut.parse(parsed.storageString) == parsed, "storageString round-trip failed for '\(token)'")
        }
    }

    @Test
    func storageStringRoundTripForwardDelete() {
        let shortcut = AppzShortcut(modifiers: [.command], keyCode: 117, keyLabel: "FwdDelete")
        #expect(shortcut.storageString == "command+fwddelete")
        #expect(AppzShortcut.parse(shortcut.storageString) == shortcut)
        #expect(AppzKeyNameResolver.keyCode(for: "fwddelete") == 117)
    }

    @Test
    func storageStringRoundTripRawKeyFallback() {
        let shortcut = AppzShortcut(modifiers: [.control], keyCode: 200, keyLabel: "Key(200)")
        #expect(shortcut.storageString == "control+key(200)")
        #expect(AppzShortcut.parse(shortcut.storageString) == shortcut)
        #expect(AppzKeyNameResolver.keyCode(for: "key(200)") == 200)
    }

    @Test
    func storageStringRoundTripFunctionModifier() {
        let shortcut = AppzShortcut(modifiers: [.command, .function], keyCode: 0, keyLabel: "A")
        #expect(shortcut.storageString == "command+function+a")
        #expect(AppzShortcut.parse(shortcut.storageString) == shortcut)
        // displayString dùng "fn" cho modifier function -> vẫn phải parse lại được
        #expect(AppzShortcut.parse(shortcut.displayString) == shortcut)
        #expect(AppzShortcut.parse("fn+a")?.modifiers == [.function])
    }

    @Test
    func parseRejectsUnknownTokensInsteadOfDroppingThem() {
        #expect(AppzShortcut.parse("cmd+hyper+a") == nil)
        #expect(AppzShortcut.parse("cmd+key(abc)") == nil)
        #expect(AppzShortcut.parse("cmd+key(99999)") == nil)
        #expect(AppzShortcut.parse("") == nil)
    }

    // MARK: - AppzKeyModifier token parsing

    @Test
    func modifierTokenInitAcceptsSymbolAndRawValue() {
        #expect(AppzKeyModifier(token: "fn") == .function)
        #expect(AppzKeyModifier(token: "FN") == .function)
        #expect(AppzKeyModifier(token: "🌐") == .function)
        #expect(AppzKeyModifier(token: "function") == .function)
        #expect(AppzKeyModifier(token: "command") == .command)
        #expect(AppzKeyModifier(token: "cmd") == nil)
        #expect(AppzKeyModifier(token: "unknown") == nil)
    }

    // MARK: - Codable: JSON config cũ (TapMouse) phải đọc được

    @Test
    func codableRoundTripKeepsShortcut() throws {
        let shortcut = AppzShortcut(modifiers: [.option, .command], keyCode: 5, keyLabel: "G")
        let data = try JSONEncoder().encode(shortcut)
        let decoded = try JSONDecoder().decode(AppzShortcut.self, from: data)
        #expect(decoded == shortcut)
        #expect(decoded.modifiers == [.option, .command])
    }

    @Test
    func decodesLegacyJSONWithUnknownModifierAndNormalizesOrder() throws {
        let json = #"{"modifiers":["command","hyper","option"],"keyCode":5,"keyLabel":"G"}"#
        let decoded = try JSONDecoder().decode(AppzShortcut.self, from: Data(json.utf8))
        // "hyper" bị bỏ riêng lẻ, thứ tự chuẩn hoá Control → Option → Shift → Command.
        #expect(decoded.modifiers == [.option, .command])
        #expect(decoded.keyCode == 5)
        #expect(decoded.keyLabel == "G")
    }

    @Test
    func decodesMissingFieldsAsDefaults() throws {
        let json = #"{"modifiers":["command"]}"#
        let decoded = try JSONDecoder().decode(AppzShortcut.self, from: Data(json.utf8))
        #expect(decoded.modifiers == [.command])
        #expect(decoded.keyCode == 0)
        #expect(decoded.keyLabel == "")
    }

    // MARK: - Recorder lifecycle (P0: keyboard lockup on window close)

    @MainActor
    @Test
    func recorderWindowControllerIsItsOwnWindowDelegate() {
        let controller = AppzShortcutRecorderWindowController()
        #expect(controller.window != nil)
        #expect(controller.window?.delegate === controller)
    }

    @MainActor
    @Test
    func recorderStopRecordingIsIdempotent() {
        let controller = AppzShortcutRecorderWindowController()
        #expect(controller.recorder.isRecording == false)
        controller.stopRecording()
        controller.stopRecording()
        #expect(controller.recorder.isRecording == false)
        #expect(controller.recorder.activeModifiers.isEmpty)
    }

    @MainActor
    @Test
    func windowWillCloseStopsRecordingWithoutEmittingShortcut() {
        let controller = AppzShortcutRecorderWindowController()
        var delivered: [AppzShortcut?] = []
        controller.completion = { delivered.append($0) }

        controller.windowWillClose(Notification(name: NSWindow.willCloseNotification, object: controller.window))

        #expect(controller.recorder.isRecording == false)
        #expect(controller.completion == nil)
        #expect(delivered.isEmpty)
    }

    @MainActor
    @Test
    func realWindowCloseStopsRecordingWithoutEmittingShortcut() {
        let controller = AppzShortcutRecorderWindowController()
        var delivered: [AppzShortcut?] = []
        controller.completion = { delivered.append($0) }

        controller.showWindow(nil)
        controller.window?.close()

        #expect(controller.recorder.isRecording == false)
        #expect(controller.completion == nil)
        #expect(delivered.isEmpty)
    }

    @MainActor
    @Test
    func recorderContentFillsWindowContentArea() {
        let controller = AppzShortcutRecorderWindowController()
        guard let window = controller.window, let contentView = window.contentView else {
            Issue.record("recorder window or content view missing")
            return
        }
        // Content SwiftUI không được nhỏ/lớn hơn vùng content của window (trước đây 340x170 vs 360x160).
        #expect(contentView.frame.size == window.contentLayoutRect.size)
    }

    // MARK: - Recorder rejects modifier-only shortcuts

    @MainActor
    @Test
    func recorderRejectsModifierOnlyButAcceptsCombinations() {
        let recorder = AppzShortcutRecorder()

        // Bấm ⌘ rồi nhả: không được ghi nhận modifier đơn lẻ (không phải global hotkey hợp lệ)
        #expect(recorder.handleRawEvent(type: .flagsChanged, keyCode: 55, modifierFlags: [.command], characters: nil))
        #expect(recorder.handleRawEvent(type: .flagsChanged, keyCode: 55, modifierFlags: [], characters: nil))
        #expect(recorder.currentShortcut == nil)
        #expect(recorder.isRecording == false)

        // Tổ hợp thật vẫn ghi nhận bình thường
        #expect(recorder.handleRawEvent(type: .keyDown, keyCode: 0, modifierFlags: [.command], characters: "a"))
        #expect(recorder.currentShortcut == AppzShortcut(modifiers: [.command], keyCode: 0, keyLabel: "A"))
        #expect(recorder.currentShortcut?.isValidGlobalHotKey == true)
    }
}
