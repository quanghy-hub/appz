import AppKit
import AppzClipboard
import Combine
import XCTest

@MainActor
final class ClipboardPanelAppKitPanelTests: XCTestCase {
    private var tempDirectory: URL!
    private var suiteName: String!
    private var defaults: UserDefaults!
    private var store: ClipboardHistoryStore!
    private var clipboardManager: ClipboardManager!
    private var appSettings: AppSettings!
    private var panel: ClipboardPanel!
    private var cancellables: Set<AnyCancellable>!

    override func setUp() {
        super.setUp()
        cancellables = []
        tempDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("translatz-panel-tests-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tempDirectory, withIntermediateDirectories: true)

        suiteName = "test.clipboard.panel.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!

        store = ClipboardHistoryStore(limit: 10, storageDirectory: tempDirectory)
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("test.panel.\(UUID().uuidString)"))
        clipboardManager = ClipboardManager(pasteboard: pasteboard)
        appSettings = AppSettings(defaults: defaults)

        panel = ClipboardPanel(
            contentRect: NSRect(x: 100, y: 100, width: 400, height: 400),
            store: store,
            clipboardManager: clipboardManager,
            appSettings: appSettings,
            pasteTargetProcessIdentifier: 1234
        )
    }

    override func tearDown() {
        cancellables = nil
        panel?.orderOut(nil)
        panel = nil
        appSettings = nil
        clipboardManager = nil
        store = nil
        defaults?.removePersistentDomain(forName: suiteName)
        defaults = nil
        try? FileManager.default.removeItem(at: tempDirectory)
        ClipboardPanel.onRequestTranslation = nil
        super.tearDown()
    }

    func testClipboardPanelInitializationAndProperties() {
        XCTAssertEqual(panel.minSize, NSSize(width: 360, height: 320))
        XCTAssertTrue(panel.isMovableByWindowBackground)
        XCTAssertEqual(panel.pasteTargetProcessIdentifier, 1234)
        XCTAssertFalse(panel.isDismissalSuspended)
        XCTAssertNotNil(panel.contentView)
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

    func testTranslationRequestsChannels() {
        var callbackReceived: String?
        ClipboardPanel.onRequestTranslation = { text in
            callbackReceived = text
        }

        let expectation = expectation(description: "translation request subject")
        var subjectReceived: String?
        ClipboardPanel.translationRequests
            .sink { text in
                subjectReceived = text
                expectation.fulfill()
            }
            .store(in: &cancellables)

        ClipboardPanel.onRequestTranslation?("Bonjour le monde")
        ClipboardPanel.translationRequests.send("Bonjour le monde")

        wait(for: [expectation], timeout: 0.15)
        XCTAssertEqual(callbackReceived, "Bonjour le monde")
        XCTAssertEqual(subjectReceived, "Bonjour le monde")
    }
}
