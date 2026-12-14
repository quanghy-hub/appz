import AppKit
import AppzHotKey
import XCTest

/// Ported from AppzHotKeyTests when `AppzShortcutRecorderWindowController` moved to TapMouse:
/// closing the window must release the high-priority event tap (P0 keyboard lockup).
@MainActor
final class AppzShortcutRecorderWindowControllerTests: XCTestCase {
    func testRecorderWindowControllerIsItsOwnWindowDelegate() {
        let controller = AppzShortcutRecorderWindowController()
        XCTAssertNotNil(controller.window)
        XCTAssertTrue(controller.window?.delegate === controller)
    }

    func testRecorderStopRecordingIsIdempotent() {
        let controller = AppzShortcutRecorderWindowController()
        XCTAssertFalse(controller.recorder.isRecording)
        controller.stopRecording()
        controller.stopRecording()
        XCTAssertFalse(controller.recorder.isRecording)
        XCTAssertTrue(controller.recorder.activeModifiers.isEmpty)
    }

    func testWindowWillCloseStopsRecordingWithoutEmittingShortcut() {
        let controller = AppzShortcutRecorderWindowController()
        var delivered: [AppzShortcut?] = []
        controller.completion = { delivered.append($0) }

        controller.windowWillClose(Notification(name: NSWindow.willCloseNotification, object: controller.window))

        XCTAssertFalse(controller.recorder.isRecording)
        XCTAssertNil(controller.completion)
        XCTAssertTrue(delivered.isEmpty)
    }

    func testRealWindowCloseStopsRecordingWithoutEmittingShortcut() {
        let controller = AppzShortcutRecorderWindowController()
        var delivered: [AppzShortcut?] = []
        controller.completion = { delivered.append($0) }

        controller.showWindow(nil)
        controller.window?.close()

        XCTAssertFalse(controller.recorder.isRecording)
        XCTAssertNil(controller.completion)
        XCTAssertTrue(delivered.isEmpty)
    }

    func testRecorderContentFillsWindowContentArea() throws {
        let controller = AppzShortcutRecorderWindowController()
        let window = try XCTUnwrap(controller.window)
        let contentView = try XCTUnwrap(window.contentView)
        // Content SwiftUI must match the window content area (was 340x170 vs 360x160).
        XCTAssertEqual(contentView.frame.size, window.contentLayoutRect.size)
    }
}
