import AppKit
import Combine
import SwiftUI
import XCTest

@MainActor
final class ClipboardPanelAppKitViewLogicTests: XCTestCase {
    private var tempDirectory: URL!
    private var suiteName: String!
    private var defaults: UserDefaults!
    private var store: ClipboardHistoryStore!
    private var clipboardManager: ClipboardManager!
    private var appSettings: AppSettings!
    private var panel: ClipboardPanel!
    private var dummyImage: NSImage!
    private var testPasteboard: NSPasteboard!
    private var cancellables: Set<AnyCancellable>!
    private var panelState: ClipboardPanelState!

    override func setUp() {
        super.setUp()
        cancellables = []
        tempDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("translatz-viewlogic-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tempDirectory, withIntermediateDirectories: true)

        suiteName = "test.clipboard.viewlogic.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!

        store = ClipboardHistoryStore(limit: 10, storageDirectory: tempDirectory)
        testPasteboard = NSPasteboard(name: NSPasteboard.Name("test.viewlogic.\(UUID().uuidString)"))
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

        dummyImage = makePNGImage()
    }

    override func tearDown() {
        cancellables = nil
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

    /// Create an NSImage that actually has PNG data (needed for store.add(.image))
    private func makePNGImage(width: Int = 10, height: Int = 10) -> NSImage {
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: width,
            pixelsHigh: height,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        )!
        let data = rep.representation(using: .png, properties: [:])!
        let image = NSImage(size: NSSize(width: width, height: height))
        image.addRepresentation(NSBitmapImageRep(data: data)!)
        return image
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

    func testFilteredItemsAndSelectedItems() throws {
        let view = makeView()
        store.add(.text("First Apple"))
        store.add(.text("Second Banana"))
        store.add(.image(dummyImage, nil))
        store.waitForWriteToComplete()

        XCTAssertEqual(view.filteredItems.count, 3)

        panelState.searchText = "Apple"
        XCTAssertEqual(view.filteredItems.count, 1)
        XCTAssertEqual(view.filteredItems.first?.preview, "First Apple")

        panelState.searchText = ""
        panelState.activeFilter = .images
        XCTAssertEqual(view.filteredItems.count, 1)
        XCTAssertEqual(view.filteredItems.first?.kind, .image)

        let first = try XCTUnwrap(store.items.first)
        view.toggleSelection(for: first)
        XCTAssertEqual(panelState.selectedItemIDs.count, 1)
        XCTAssertEqual(panelState.selectedItemIDs.first, first.id)

        view.toggleSelection(for: first)
        XCTAssertTrue(panelState.selectedItemIDs.isEmpty)
    }

    func testDeleteItem() throws {
        let view = makeView()
        store.add(.text("To be deleted"))
        let item = try XCTUnwrap(store.items.first)

        panelState.selectedItemIDs = [item.id]
        view.delete(item)

        XCTAssertFalse(store.items.contains { $0.id == item.id })
        XCTAssertFalse(panelState.selectedItemIDs.contains(item.id))
    }

    func testPasteItem() throws {
        let view = makeView()
        store.add(.text("Text to paste"))
        let item = try XCTUnwrap(store.items.first)

        var pastedPid: pid_t?
        view.paste(
            item,
            delayExecution: { block in
                block()
            },
            pasteClipboard: { pid in
                pastedPid = pid
            }
        )

        XCTAssertEqual(pastedPid, 7777)
        XCTAssertNil(panelState.pendingPasteItemID)

        // Calling when pendingPasteItemID is set should be ignored
        panelState.pendingPasteItemID = UUID()
        pastedPid = nil
        view.paste(item, delayExecution: { $0() }, pasteClipboard: { pastedPid = $0 })
        XCTAssertNil(pastedPid)
    }

    func testMoveItem() throws {
        let view = makeView()
        let fileContent = ClipboardContent.fileURL(URL(fileURLWithPath: "/tmp/sample.txt"), isDirectory: false)
        store.add(fileContent)
        let item = try XCTUnwrap(store.items.first)

        var pastedPid: pid_t?
        view.move(
            item,
            delayExecution: { block in
                block()
            },
            pasteMove: { pid in
                pastedPid = pid
            }
        )

        XCTAssertEqual(pastedPid, 7777)
        XCTAssertNil(panelState.pendingPasteItemID)

        // Non-file/folder item is ignored
        store.add(.text("Regular text"))
        let textItem = try XCTUnwrap(store.items.first(where: { $0.kind == .text }))
        pastedPid = nil
        view.move(textItem, delayExecution: { $0() }, pasteMove: { pastedPid = $0 })
        XCTAssertNil(pastedPid)
    }

    func testTranslateItem() throws {
        let view = makeView()
        store.add(.text("Translate this sentence"))
        let item = try XCTUnwrap(store.items.first)

        var callbackText: String?
        ClipboardPanel.onRequestTranslation = { text in
            callbackText = text
        }

        var subjectText: String?
        ClipboardPanel.translationRequests
            .sink { subjectText = $0 }
            .store(in: &cancellables)

        view.translate(item)
        XCTAssertEqual(callbackText, "Translate this sentence")
        XCTAssertEqual(subjectText, "Translate this sentence")

        // Item with empty text is ignored
        store.add(.text("   \n  "))
        let blankItem = try XCTUnwrap(store.items.first)
        callbackText = nil
        view.translate(blankItem)
        XCTAssertNil(callbackText)
    }

    func testOpenSearchHelper() {
        let view = makeView()
        var openedURL: URL?

        let success = view.openSearch(for: "swift language") { url in
            openedURL = url
            return true
        }

        XCTAssertTrue(success)
        XCTAssertEqual(openedURL?.absoluteString, "https://www.google.com/search?q=swift%20language")
    }

    func testSearchItem() throws {
        let view = makeView()

        // Text item
        store.add(.text("Query Text"))
        let textItem = try XCTUnwrap(store.items.first(where: { $0.kind == .text }))
        var searchedURL: URL?
        view.search(textItem, opener: { url in
            searchedURL = url
            return true
        })
        XCTAssertEqual(searchedURL?.absoluteString, "https://www.google.com/search?q=Query%20Text")

        // File item
        let fileContent = ClipboardContent.fileURL(URL(fileURLWithPath: "/tmp/testfile.txt"), isDirectory: false)
        store.add(fileContent)
        let fileItem = try XCTUnwrap(store.items.first(where: { $0.kind == .file }))
        var viewedURLs: [URL]?
        view.search(fileItem, fileViewer: { urls in
            viewedURLs = urls
        })
        XCTAssertEqual(viewedURLs?.first?.path, "/tmp/testfile.txt")

        // Image item (not searchable)
        store.add(.image(dummyImage, nil))
        store.waitForWriteToComplete()
        let imageItem = try XCTUnwrap(store.items.first(where: { $0.kind == .image }))
        searchedURL = nil
        viewedURLs = nil
        view.search(imageItem, opener: { searchedURL = $0; return true }, fileViewer: { viewedURLs = $0 })
        XCTAssertNil(searchedURL)
        XCTAssertNil(viewedURLs)
    }

    func testRunOCRForItem() async throws {
        let view = makeView()
        store.add(.image(dummyImage, nil))
        store.waitForWriteToComplete()
        let imageItem = try XCTUnwrap(store.items.first(where: { $0.kind == .image }))

        let expectation = expectation(description: "OCR item runs and saves text")
        view.runOCR(for: imageItem, recognizer: { _ in "Recognized from Item" })

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            XCTAssertNil(self.panelState.activeOCRItemID)
            XCTAssertEqual(self.testPasteboard.string(forType: .string), "Recognized from Item")
            expectation.fulfill()
        }

        await fulfillment(of: [expectation], timeout: 0.15)
    }

    func testPreviewItem() throws {
        let view = makeView()
        store.add(.text("Preview this text"))
        let item = try XCTUnwrap(store.items.first)

        view.preview(item)
        XCTAssertTrue(ClipboardPreviewPresenter.shared.isShowing)
        XCTAssertTrue(panel.isDismissalSuspended)

        ClipboardPreviewPresenter.shared.panel?.closePreview()
        XCTAssertFalse(ClipboardPreviewPresenter.shared.isShowing)
        XCTAssertFalse(panel.isDismissalSuspended)
    }
}
