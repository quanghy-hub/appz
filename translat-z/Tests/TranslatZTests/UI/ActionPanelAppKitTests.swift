import AppKit
import AppzClipboard
import XCTest

/// Tests for ActionPanel construction, panelActions wiring, and orderOut behaviour.
/// Non-body parts only (construction, weak reference, orderOut clears contentView).
@MainActor
final class ActionPanelAppKitTests: XCTestCase {
    // MARK: - Helpers

    private var tempDirectory: URL!
    private var mockActions: MockActionPanelActions!

    override func setUp() {
        super.setUp()
        tempDirectory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try? FileManager.default.createDirectory(at: tempDirectory, withIntermediateDirectories: true)
        mockActions = MockActionPanelActions(tempDirectory: tempDirectory)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: tempDirectory)
        mockActions = nil
        super.tearDown()
    }

    private func makeTextPanel(text: String = "Hello") -> ActionPanel {
        let manager = TranslationManager()
        let selection = CapturedSelection(kind: .text(text), sourceProcessIdentifier: 0)
        return ActionPanel(
            contentRect: NSRect(x: 0, y: 0, width: 166, height: 48),
            manager: manager,
            selection: selection,
            panelActions: mockActions
        )
    }

    private func makeImagePanel() -> ActionPanel {
        let manager = TranslationManager()
        let image = NSImage(size: NSSize(width: 10, height: 10))
        let selection = CapturedSelection(kind: .image(image, nil), sourceProcessIdentifier: 0)
        return ActionPanel(
            contentRect: NSRect(x: 0, y: 0, width: 166, height: 48),
            manager: manager,
            selection: selection,
            panelActions: mockActions
        )
    }

    // MARK: - Construction

    func testActionPanelIsNSPanel() {
        let panel = makeTextPanel()
        XCTAssertTrue(panel is NSPanel)
    }

    func testActionPanelHasContentView() {
        let panel = makeTextPanel()
        XCTAssertNotNil(panel.contentView)
    }

    func testActionPanelStoresPanelActions() {
        let panel = makeTextPanel()
        XCTAssertTrue(panel.panelActions === mockActions)
    }

    func testActionPanelWithNilPanelActionsIsAllowed() {
        let manager = TranslationManager()
        let selection = CapturedSelection(kind: .text("test"), sourceProcessIdentifier: 0)
        let panel = ActionPanel(
            contentRect: NSRect(x: 0, y: 0, width: 166, height: 48),
            manager: manager,
            selection: selection,
            panelActions: nil
        )
        XCTAssertNil(panel.panelActions)
    }

    func testActionPanelHasFloatingWindowLevel() {
        let panel = makeTextPanel()
        XCTAssertEqual(panel.level, .floating)
    }

    func testActionPanelHasBorderlessStyle() {
        let panel = makeTextPanel()
        XCTAssertTrue(panel.styleMask.contains(.borderless))
    }

    func testActionPanelHasNonActivatingStyle() {
        let panel = makeTextPanel()
        XCTAssertTrue(panel.styleMask.contains(.nonactivatingPanel))
    }

    func testActionPanelCanBecomeKey() {
        let panel = makeTextPanel()
        XCTAssertTrue(panel.canBecomeKey)
    }

    func testActionPanelDoesNotHideOnDeactivate() {
        let panel = makeTextPanel()
        XCTAssertFalse(panel.hidesOnDeactivate)
    }

    func testActionPanelIsNotReleasedWhenClosed() {
        let panel = makeTextPanel()
        XCTAssertFalse(panel.isReleasedWhenClosed)
    }

    func testActionPanelHasShadow() {
        let panel = makeTextPanel()
        XCTAssertTrue(panel.hasShadow)
    }

    // MARK: - Image selection

    func testActionPanelWithImageSelectionHasContentView() {
        let panel = makeImagePanel()
        XCTAssertNotNil(panel.contentView)
    }

    // MARK: - orderOut clears contentView

    func testOrderOutClearsContentView() {
        let panel = makeTextPanel()
        XCTAssertNotNil(panel.contentView, "contentView must be set before orderOut")
        panel.orderFront(nil)
        panel.orderOut(nil)
        XCTAssertNil(panel.contentView, "orderOut must set contentView = nil to tear down SwiftUI hosting")
    }

    func testOrderOutIsIdempotent() {
        let panel = makeTextPanel()
        panel.orderFront(nil)
        panel.orderOut(nil)
        panel.orderOut(nil) // second call must not crash
        XCTAssertNil(panel.contentView)
    }

    // MARK: - Weak reference to panelActions

    func testPanelActionsReferenceIsWeak() {
        let manager = TranslationManager()
        let selection = CapturedSelection(kind: .text("weak test"), sourceProcessIdentifier: 0)
        var localActions: MockActionPanelActions? = MockActionPanelActions(tempDirectory: tempDirectory)
        let panel = ActionPanel(
            contentRect: NSRect(x: 0, y: 0, width: 166, height: 48),
            manager: manager,
            selection: selection,
            panelActions: localActions
        )
        XCTAssertNotNil(panel.panelActions)
        localActions = nil
        XCTAssertNil(panel.panelActions, "panelActions must be a weak reference and become nil when owner is released")
    }

    // MARK: - Content rect

    func testActionPanelContentRect() {
        let rect = NSRect(x: 0, y: 0, width: 200, height: 60)
        let manager = TranslationManager()
        let selection = CapturedSelection(kind: .text("rect"), sourceProcessIdentifier: 0)
        let panel = ActionPanel(
            contentRect: rect,
            manager: manager,
            selection: selection,
            panelActions: nil
        )
        XCTAssertEqual(panel.frame.width, 200)
        XCTAssertEqual(panel.frame.height, 60)
    }
}

// MARK: - Test doubles

@MainActor
private final class MockActionPanelActions: PanelActions {
    let clipboardManager = ClipboardManager()
    let clipboardHistoryStore: ClipboardHistoryStore!

    init(tempDirectory: URL) {
        clipboardHistoryStore = ClipboardHistoryStore(storageDirectory: tempDirectory)
    }
}
