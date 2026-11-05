import AppKit
@testable import TranslatZ
import XCTest

@MainActor
final class ActionPanelLogicTests: XCTestCase {
    private var tempDirectory: URL!

    override func setUp() {
        super.setUp()
        tempDirectory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try? FileManager.default.createDirectory(at: tempDirectory, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: tempDirectory)
        super.tearDown()
    }

    func testSaveImageThrowsWhenEncodingFails() {
        let emptyImage = NSImage()
        XCTAssertThrowsError(try ActionPanelActionHandler.saveImage(emptyImage, data: nil, destinationDirectory: tempDirectory)) { error in
            XCTAssertEqual(error as? ActionPanelError, ActionPanelError.imageEncodingFailed)
        }
    }

    func testSaveImageWritesToFileSuccessfully() throws {
        let image = NSImage(size: NSSize(width: 10, height: 10))
        image.lockFocus()
        NSColor.red.setFill()
        NSRect(x: 0, y: 0, width: 10, height: 10).fill()
        image.unlockFocus()

        let writtenURL = try ActionPanelActionHandler.saveImage(image, data: image.pngData, destinationDirectory: tempDirectory)
        XCTAssertTrue(FileManager.default.fileExists(atPath: writtenURL.path))
    }

    func testSaveImageThrowsWhenDestinationDirectoryIsMissing() {
        let image = NSImage(size: NSSize(width: 10, height: 10))
        XCTAssertThrowsError(try ActionPanelActionHandler.saveImage(image, data: Data([1, 2, 3]), destinationDirectory: nil)) { error in
            XCTAssertEqual(error as? ActionPanelError, ActionPanelError.downloadsDirectoryUnavailable)
        }
    }

    func testCopyTextRoutesThroughPanelActions() {
        let mockActions = MockPanelActions(tempDirectory: tempDirectory)
        let text = "Sample clipboard text \(UUID().uuidString)"

        ActionPanelActionHandler.copyText(text, panelActions: mockActions)

        XCTAssertEqual(mockActions.clipboardHistoryStore.items.first?.text, text)
    }

    func testCopyImageRoutesThroughPanelActions() {
        let mockActions = MockPanelActions(tempDirectory: tempDirectory)
        let image = NSImage(size: NSSize(width: 10, height: 10))
        image.lockFocus()
        NSColor.blue.setFill()
        NSRect(x: 0, y: 0, width: 10, height: 10).fill()
        image.unlockFocus()

        ActionPanelActionHandler.copyImage(image, data: image.pngData, panelActions: mockActions)

        XCTAssertEqual(mockActions.clipboardHistoryStore.items.first?.kind, .image)
    }

    func testProcessOCRResultAddsToHistoryAndRoutesTranslation() {
        let mockActions = MockPanelActions(tempDirectory: tempDirectory)
        let ocrText = "Recognized Text"
        var translated: String?

        ActionPanelActionHandler.processOCRResult(
            recognizedText: ocrText,
            shouldSearch: false,
            panelActions: mockActions,
            callbacks: ActionPanelActionHandler.OCRCallbacks(
                onSearch: { _ in },
                onSearchImages: {},
                onTranslate: { text in translated = text }
            )
        )

        XCTAssertEqual(translated, ocrText)
        XCTAssertEqual(mockActions.clipboardHistoryStore.items.first?.text, ocrText)
    }

    func testProcessOCRResultWithSearchAndEmptyTextOpensGoogleImages() {
        var openedGoogleImages = false
        var searchedQuery: String?

        ActionPanelActionHandler.processOCRResult(
            recognizedText: "",
            shouldSearch: true,
            panelActions: nil,
            callbacks: ActionPanelActionHandler.OCRCallbacks(
                onSearch: { query in searchedQuery = query },
                onSearchImages: { openedGoogleImages = true },
                onTranslate: { _ in }
            )
        )

        XCTAssertTrue(openedGoogleImages)
        XCTAssertNil(searchedQuery)
    }

    func testProcessOCRResultWithSearchAndRecognizedTextSearches() {
        var openedGoogleImages = false
        var searchedQuery: String?

        ActionPanelActionHandler.processOCRResult(
            recognizedText: "Search terms",
            shouldSearch: true,
            panelActions: nil,
            callbacks: ActionPanelActionHandler.OCRCallbacks(
                onSearch: { query in searchedQuery = query },
                onSearchImages: { openedGoogleImages = true },
                onTranslate: { _ in }
            )
        )

        XCTAssertFalse(openedGoogleImages)
        XCTAssertEqual(searchedQuery, "Search terms")
    }

    func testProcessOCRResultWithEmptyTextAndNoSearchDoesNothing() {
        var translated: String?

        ActionPanelActionHandler.processOCRResult(
            recognizedText: "",
            shouldSearch: false,
            panelActions: nil,
            callbacks: ActionPanelActionHandler.OCRCallbacks(
                onSearch: { _ in },
                onSearchImages: {},
                onTranslate: { text in translated = text }
            )
        )

        XCTAssertNil(translated)
    }

    func testActionPanelErrorDescriptions() {
        XCTAssertEqual(ActionPanelError.imageEncodingFailed.errorDescription, "Failed to encode image")
        XCTAssertEqual(ActionPanelError.downloadsDirectoryUnavailable.errorDescription, "Downloads folder unavailable")
    }

    func testCopyTextFallsBackWhenPanelActionsIsNil() {
        let testPasteboard = NSPasteboard(name: NSPasteboard.Name(UUID().uuidString))
        let text = "Fallback text \(UUID().uuidString)"
        ActionPanelActionHandler.copyText(text, panelActions: nil, fallbackPasteboard: testPasteboard)
        XCTAssertEqual(testPasteboard.string(forType: .string), text)
    }

    func testCopyImageFallsBackWhenPanelActionsIsNil() {
        let testPasteboard = NSPasteboard(name: NSPasteboard.Name(UUID().uuidString))
        let image = NSImage(size: NSSize(width: 8, height: 8))
        ActionPanelActionHandler.copyImage(image, data: Data([1, 2, 3]), panelActions: nil, fallbackPasteboard: testPasteboard)
        XCTAssertEqual(testPasteboard.data(forType: .png), Data([1, 2, 3]))
    }
}

@MainActor
private final class MockPanelActions: PanelActions {
    let clipboardManager = ClipboardManager()
    let clipboardHistoryStore: ClipboardHistoryStore!

    init(tempDirectory: URL) {
        clipboardHistoryStore = ClipboardHistoryStore(
            storageDirectory: tempDirectory
        )
    }
}
