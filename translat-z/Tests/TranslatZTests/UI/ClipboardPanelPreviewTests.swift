import AppKit
@testable import TranslatZ
import XCTest

@MainActor
final class ClipboardPanelPreviewTests: XCTestCase {
    func testShowInvokesPreviousCloseActionBeforeReplacingIt() {
        let presenter = ClipboardPreviewPresenter.shared
        let dummyWindow = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 200, height: 200),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )

        var firstCloseCalled = false
        var secondCloseCalled = false

        presenter.show(text: "First text", owner: dummyWindow) {
            firstCloseCalled = true
        }

        XCTAssertFalse(firstCloseCalled, "First close action should not be called immediately")

        // Calling show again before closing must invoke the first closeAction
        presenter.show(text: "Second text", owner: dummyWindow) {
            secondCloseCalled = true
        }

        XCTAssertTrue(firstCloseCalled, "Previous close action must be invoked before replacing")
        XCTAssertFalse(secondCloseCalled, "Second close action should not be called yet")
    }
}
