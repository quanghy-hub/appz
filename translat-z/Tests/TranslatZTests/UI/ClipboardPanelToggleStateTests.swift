import AppKit
@testable import TranslatZ
import XCTest

final class ClipboardPanelToggleStateTests: XCTestCase {
    func testClipboardPanelToggleStateRejectsToggleDuringTransition() {
        var state = ClipboardPanelToggleState()

        XCTAssertEqual(state.beginToggle(isVisible: false), .show)
        XCTAssertNil(state.beginToggle(isVisible: false))
    }

    func testClipboardPanelToggleStateAllowsNextToggleAfterTransition() {
        var state = ClipboardPanelToggleState()
        let show = state.beginToggle(isVisible: false)

        XCTAssertNotNil(show)
        state.finish()

        XCTAssertEqual(state.beginToggle(isVisible: true), .hide)
    }
}
