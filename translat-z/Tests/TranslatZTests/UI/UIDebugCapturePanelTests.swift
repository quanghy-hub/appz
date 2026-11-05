import AppKit
@testable import TranslatZ
import XCTest

@MainActor
final class UIDebugCapturePanelTests: XCTestCase {
    private var tempDirectory: URL!

    override func setUp() {
        super.setUp()
        tempDirectory = FileManager.default.temporaryDirectory.appendingPathComponent("UIDebugPanelTests-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tempDirectory, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: tempDirectory)
        super.tearDown()
    }

    func testUIDebugCapturePanelInitialization() {
        let store = ClipboardHistoryStore(limit: 10, storageDirectory: tempDirectory)
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("test.panel.\(UUID().uuidString)"))
        let clipboardManager = ClipboardManager(pasteboard: pasteboard)
        let image = NSImage(size: NSSize(width: 80, height: 80))

        let panel = UIDebugCapturePanel(
            contentRect: NSRect(x: 100, y: 100, width: 850, height: 550),
            store: store,
            clipboardManager: clipboardManager,
            capturedImage: image
        )

        XCTAssertEqual(panel.title, "AI UI Debug Capture")
        XCTAssertEqual(panel.level, .floating)
        XCTAssertTrue(panel.isMovableByWindowBackground)
        XCTAssertFalse(panel.isReleasedWhenClosed)
        XCTAssertEqual(panel.minSize, NSSize(width: 820, height: 520))

        XCTAssertNotNil(panel.contentView)
        panel.contentView?.layout()
    }
}
