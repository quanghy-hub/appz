import AppKit
import XCTest

/// Tests for FlatPanel key/resign behaviour and outside-click monitor idempotency.
@MainActor
final class FlatPanelAppKitTests: XCTestCase {
    // MARK: - Helpers

    private func makePanel() -> FlatPanel {
        let manager = TranslationManager()
        let settings = AppSettings()
        return FlatPanel(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 300),
            manager: manager,
            appSettings: settings
        )
    }

    // MARK: - Initialisation

    func testFlatPanelIsNSPanel() {
        let panel = makePanel()
        XCTAssertTrue(panel is NSPanel)
    }

    func testFlatPanelHasCorrectStyleFlags() {
        let panel = makePanel()
        XCTAssertTrue(panel.styleMask.contains(.borderless))
        XCTAssertTrue(panel.styleMask.contains(.nonactivatingPanel))
        XCTAssertTrue(panel.styleMask.contains(.resizable), "FlatPanel is created with resizable:true")
    }

    func testFlatPanelIsMovableByWindowBackground() {
        let panel = makePanel()
        XCTAssertTrue(panel.isMovableByWindowBackground)
    }

    func testFlatPanelCanBecomeKey() {
        let panel = makePanel()
        XCTAssertTrue(panel.canBecomeKey)
    }

    func testFlatPanelHasShadow() {
        let panel = makePanel()
        XCTAssertTrue(panel.hasShadow)
    }

    func testFlatPanelDoesNotHideOnDeactivate() {
        let panel = makePanel()
        XCTAssertFalse(panel.hidesOnDeactivate)
    }

    func testFlatPanelIsNotReleasedWhenClosed() {
        let panel = makePanel()
        XCTAssertFalse(panel.isReleasedWhenClosed)
    }

    func testFlatPanelBackgroundIsTransparent() {
        let panel = makePanel()
        // transparent background → alphaComponent is 0
        XCTAssertEqual(panel.backgroundColor.alphaComponent, 0, accuracy: 0.001)
    }

    func testFlatPanelHasFloatingLevel() {
        let panel = makePanel()
        XCTAssertEqual(panel.level, .floating)
    }

    func testFlatPanelHasContentView() {
        let panel = makePanel()
        XCTAssertNotNil(panel.contentView, "contentView should be set via NSHostingView")
    }

    // MARK: - resignKey hides the panel

    func testResignKeyOrdersOutPanel() {
        let panel = makePanel()
        // order the panel in first so it has a window number context
        panel.orderFront(nil)
        XCTAssertTrue(panel.isVisible, "Panel should be visible after orderFront")

        panel.resignKey()
        // resignKey calls orderOut which hides the panel
        XCTAssertFalse(panel.isVisible, "Panel should not be visible after resignKey")
    }

    // MARK: - orderOut idempotency (stop monitor multiple times)

    func testOrderOutIsIdempotent() {
        let panel = makePanel()
        panel.orderFront(nil)
        // Calling orderOut multiple times must not crash (monitor.stop() is idempotent)
        panel.orderOut(nil)
        panel.orderOut(nil)
        panel.orderOut(nil)
        XCTAssertFalse(panel.isVisible)
    }

    func testStartOutsideClickDismissalThenOrderOutDoesNotCrash() {
        let panel = makePanel()
        panel.orderFront(nil)
        panel.startOutsideClickDismissal()
        panel.orderOut(nil) // should stop monitor without crash
        panel.orderOut(nil) // second stop – idempotent
        XCTAssertFalse(panel.isVisible)
    }

    func testStartOutsideClickDismissalMultipleTimesDoesNotCrash() {
        let panel = makePanel()
        panel.orderFront(nil)
        // Starting the dismissal monitor multiple times must not crash
        panel.startOutsideClickDismissal()
        panel.startOutsideClickDismissal()
        panel.orderOut(nil)
        XCTAssertFalse(panel.isVisible)
    }

    // MARK: - Content rect respected

    func testContentRectIsRespected() {
        let rect = NSRect(x: 0, y: 0, width: 123, height: 456)
        let manager = TranslationManager()
        let settings = AppSettings()
        let panel = FlatPanel(contentRect: rect, manager: manager, appSettings: settings)
        XCTAssertEqual(panel.frame.width, 123)
        XCTAssertEqual(panel.frame.height, 456)
    }
}
