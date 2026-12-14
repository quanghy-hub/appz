import AppKit
import AppzClipboard
import Combine
import XCTest

@MainActor
final class ClipboardPanelAppKitPanelTests: XCTestCase {
    private var harness: ClipboardPanelHarness!
    private var cancellables: Set<AnyCancellable>!
    private var tempDirectory: URL! { get { harness.tempDirectory } set { harness.tempDirectory = newValue } }
    private var suiteName: String! { get { harness.suiteName } set { harness.suiteName = newValue } }
    private var defaults: UserDefaults! { get { harness.defaults } set { harness.defaults = newValue } }
    private var store: ClipboardHistoryStore! { get { harness.store } set { harness.store = newValue } }
    private var clipboardManager: ClipboardManager! { get { harness.clipboardManager } set { harness.clipboardManager = newValue } }
    private var appSettings: AppSettings! { get { harness.appSettings } set { harness.appSettings = newValue } }
    private var panel: ClipboardPanel! { get { harness.panel } set { harness.panel = newValue } }
    private var testPasteboard: NSPasteboard! { get { harness.testPasteboard } set { harness.testPasteboard = newValue } }

    override func setUp() {
        super.setUp()
        cancellables = []
        harness = ClipboardPanelHarness(label: "panel", pasteTargetProcessIdentifier: 1234)
    }

    override func tearDown() {
        cancellables = nil
        harness.tearDown()
        harness = nil
        super.tearDown()
    }

    func testUpdatePasteTargetProcessIdentifier() {
        let initialContentView = panel.contentView

        panel.updatePasteTargetProcessIdentifier(1234)
        XCTAssertTrue(panel.contentView === initialContentView, "Should be no-op when process identifier does not change")

        panel.updatePasteTargetProcessIdentifier(5678)
        XCTAssertEqual(panel.pasteTargetProcessIdentifier, 5678)
        XCTAssertFalse(panel.contentView === initialContentView, "Content view should be re-installed with new pid")
    }

    func testSuspensionForScreenCapture() {
        XCTAssertFalse(panel.isDismissalSuspended)

        panel.suspendDismissalForScreenCapture()
        XCTAssertTrue(panel.isDismissalSuspended)

        panel.resumeDismissalAfterScreenCapture()
        XCTAssertFalse(panel.isDismissalSuspended)

        // Resuming beyond 0 should not go below 0
        panel.resumeDismissalAfterScreenCapture()
        XCTAssertFalse(panel.isDismissalSuspended)
    }

    func testSuspensionForPreview() {
        XCTAssertFalse(panel.isDismissalSuspended)

        panel.suspendDismissalForPreview()
        XCTAssertTrue(panel.isDismissalSuspended)

        panel.resumeDismissalAfterPreview()
        XCTAssertFalse(panel.isDismissalSuspended)
    }

    func testResignKeyOrdersOutWhenNotSuspended() {
        panel.makeKeyAndOrderFront(nil)
        XCTAssertTrue(panel.isVisible)

        panel.resignKey()
        XCTAssertFalse(panel.isVisible)
    }

    func testResignKeyDoesNotOrderOutWhenDismissalIsSuspended() {
        panel.makeKeyAndOrderFront(nil)
        panel.suspendDismissalForPreview()

        panel.resignKey()
        XCTAssertTrue(panel.isVisible)

        panel.resumeDismissalAfterPreview()
        panel.resignKey()
        XCTAssertFalse(panel.isVisible)
    }

    func testStartOutsideClickDismissalAndOrderOut() {
        panel.makeKeyAndOrderFront(nil)
        panel.startOutsideClickDismissal()
        XCTAssertTrue(panel.isVisible)

        panel.orderOut(nil)
        XCTAssertFalse(panel.isVisible)
    }

    func testTranslationRequestCallbackChannel() {
        var callbackReceived: String?
        ClipboardPanel.onRequestTranslation = { text in
            callbackReceived = text
        }

        ClipboardPanel.onRequestTranslation?("Bonjour le monde")

        XCTAssertEqual(callbackReceived, "Bonjour le monde")
    }
}
