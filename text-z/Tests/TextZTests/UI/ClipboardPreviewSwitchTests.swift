import AppKit
import AppzClipboard
import SwiftUI
import XCTest

@MainActor
final class ClipboardPreviewSwitchTests: XCTestCase {
    private var harness: ClipboardPanelHarness!
    private var tempDirectory: URL! { get { harness.tempDirectory } set { harness.tempDirectory = newValue } }
    private var suiteName: String! { get { harness.suiteName } set { harness.suiteName = newValue } }
    private var defaults: UserDefaults! { get { harness.defaults } set { harness.defaults = newValue } }
    private var store: ClipboardHistoryStore! { get { harness.store } set { harness.store = newValue } }
    private var clipboardManager: ClipboardManager! { get { harness.clipboardManager } set { harness.clipboardManager = newValue } }
    private var appSettings: AppSettings! { get { harness.appSettings } set { harness.appSettings = newValue } }
    private var panel: ClipboardPanel! { get { harness.panel } set { harness.panel = newValue } }
    private var panelState: ClipboardPanelState! { get { harness.panelState } set { harness.panelState = newValue } }
    private var dummyImage: NSImage! { get { harness.dummyImage } set { harness.dummyImage = newValue } }
    private var testPasteboard: NSPasteboard! { get { harness.testPasteboard } set { harness.testPasteboard = newValue } }

    override func setUp() {
        super.setUp()
        harness = ClipboardPanelHarness(label: "previewswitch", pasteTargetProcessIdentifier: 7777)
    }

    override func tearDown() {
        ClipboardPreviewPresenter.shared.panel?.closePreview()
        harness.tearDown()
        harness = nil
        super.tearDown()
    }

    private func makeView() -> ClipboardPanelView {
        harness.makeView()
    }

    func testPreviewItemSwitchKeepsDismissalSuspendedUntilClosed() {
        let view = makeView()
        store.add(.text("Item A"))
        store.add(.text("Item B"))
        let itemB = store.items[0]
        let itemA = store.items[1]

        view.preview(itemA)
        XCTAssertTrue(panel.isDismissalSuspended)
        XCTAssertTrue(ClipboardPreviewPresenter.shared.panel?.isVisible == true)

        view.preview(itemB)
        XCTAssertTrue(panel.isDismissalSuspended)
        XCTAssertTrue(ClipboardPreviewPresenter.shared.panel?.isVisible == true)

        ClipboardPreviewPresenter.shared.panel?.closePreview()
        XCTAssertFalse(ClipboardPreviewPresenter.shared.panel?.isVisible == true)
        XCTAssertFalse(panel.isDismissalSuspended)
    }

    func testPreviewItemThenCloseRestoresDismissal() throws {
        let view = makeView()
        store.add(.text("Item A"))
        let itemA = try XCTUnwrap(store.items.first)

        view.preview(itemA)
        XCTAssertTrue(panel.isDismissalSuspended)
        XCTAssertTrue(ClipboardPreviewPresenter.shared.panel?.isVisible == true)

        ClipboardPreviewPresenter.shared.panel?.closePreview()
        XCTAssertFalse(ClipboardPreviewPresenter.shared.panel?.isVisible == true)
        XCTAssertFalse(panel.isDismissalSuspended)
    }

    func testThreePreviewsInARowThenCloseHasNoNegativeDrift() {
        let view = makeView()
        store.add(.text("Item A"))
        store.add(.text("Item B"))
        store.add(.text("Item C"))
        let itemC = store.items[0]
        let itemB = store.items[1]
        let itemA = store.items[2]

        view.preview(itemA)
        XCTAssertTrue(panel.isDismissalSuspended)

        view.preview(itemB)
        XCTAssertTrue(panel.isDismissalSuspended)

        view.preview(itemC)
        XCTAssertTrue(panel.isDismissalSuspended)

        ClipboardPreviewPresenter.shared.panel?.closePreview()
        XCTAssertFalse(panel.isDismissalSuspended)

        panel.suspendDismissalForPreview()
        XCTAssertTrue(panel.isDismissalSuspended)
        panel.resumeDismissalAfterPreview()
        XCTAssertFalse(panel.isDismissalSuspended)
    }
}
