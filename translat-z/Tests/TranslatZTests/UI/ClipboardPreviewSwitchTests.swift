import AppKit
import AppzClipboard
import SwiftUI
import XCTest

@MainActor
final class ClipboardPreviewSwitchTests: XCTestCase {
    private var tempDirectory: URL!
    private var suiteName: String!
    private var defaults: UserDefaults!
    private var store: ClipboardHistoryStore!
    private var clipboardManager: ClipboardManager!
    private var appSettings: AppSettings!
    private var panel: ClipboardPanel!
    private var testPasteboard: NSPasteboard!
    private var panelState: ClipboardPanelState!

    override func setUp() {
        super.setUp()
        tempDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("translatz-previewswitch-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tempDirectory, withIntermediateDirectories: true)

        suiteName = "test.clipboard.previewswitch.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!

        store = ClipboardHistoryStore(limit: 10, storageDirectory: tempDirectory)
        testPasteboard = NSPasteboard(name: NSPasteboard.Name("test.previewswitch.\(UUID().uuidString)"))
        clipboardManager = ClipboardManager(pasteboard: testPasteboard)
        appSettings = AppSettings(defaults: defaults)
        panelState = ClipboardPanelState()

        panel = ClipboardPanel(
            contentRect: NSRect(x: 100, y: 100, width: 400, height: 400),
            store: store,
            clipboardManager: clipboardManager,
            appSettings: appSettings,
            pasteTargetProcessIdentifier: 7777
        )
    }

    override func tearDown() {
        ClipboardPreviewPresenter.shared.panel?.closePreview()
        panel?.orderOut(nil)
        panel = nil
        panelState = nil
        appSettings = nil
        clipboardManager = nil
        testPasteboard = nil
        store = nil
        defaults?.removePersistentDomain(forName: suiteName)
        defaults = nil
        try? FileManager.default.removeItem(at: tempDirectory)
        ClipboardPanel.onRequestTranslation = nil
        super.tearDown()
    }

    private func makeView() -> ClipboardPanelView {
        ClipboardPanelView(
            store: store,
            clipboardManager: clipboardManager,
            appSettings: appSettings,
            pasteTargetProcessIdentifier: 7777,
            panel: panel,
            state: panelState
        )
    }

    func testPreviewItemSwitchKeepsDismissalSuspendedUntilClosed() {
        let view = makeView()
        store.add(.text("Item A"))
        store.add(.text("Item B"))
        let itemB = store.items[0]
        let itemA = store.items[1]

        view.preview(itemA)
        XCTAssertTrue(panel.isDismissalSuspended)
        XCTAssertTrue(ClipboardPreviewPresenter.shared.isShowing)

        view.preview(itemB)
        XCTAssertTrue(panel.isDismissalSuspended)
        XCTAssertTrue(ClipboardPreviewPresenter.shared.isShowing)

        ClipboardPreviewPresenter.shared.panel?.closePreview()
        XCTAssertFalse(ClipboardPreviewPresenter.shared.isShowing)
        XCTAssertFalse(panel.isDismissalSuspended)
    }

    func testPreviewItemThenCloseRestoresDismissal() throws {
        let view = makeView()
        store.add(.text("Item A"))
        let itemA = try XCTUnwrap(store.items.first)

        view.preview(itemA)
        XCTAssertTrue(panel.isDismissalSuspended)
        XCTAssertTrue(ClipboardPreviewPresenter.shared.isShowing)

        ClipboardPreviewPresenter.shared.panel?.closePreview()
        XCTAssertFalse(ClipboardPreviewPresenter.shared.isShowing)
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
