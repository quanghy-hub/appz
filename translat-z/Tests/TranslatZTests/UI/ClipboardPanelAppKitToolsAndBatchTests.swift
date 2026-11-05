import AppKit
import SwiftUI
import XCTest

@MainActor
final class ClipboardPanelAppKitToolsAndBatchTests: XCTestCase {
    private var tempDirectory: URL!
    private var suiteName: String!
    private var defaults: UserDefaults!
    private var store: ClipboardHistoryStore!
    private var clipboardManager: ClipboardManager!
    private var appSettings: AppSettings!
    private var panel: ClipboardPanel!
    private var dummyImage: NSImage!
    private var testPasteboard: NSPasteboard!
    private var panelState: ClipboardPanelState!

    override func setUp() {
        super.setUp()
        tempDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("translatz-tools-batch-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tempDirectory, withIntermediateDirectories: true)

        suiteName = "test.clipboard.tools.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!

        store = ClipboardHistoryStore(limit: 10, storageDirectory: tempDirectory)
        testPasteboard = NSPasteboard(name: NSPasteboard.Name("test.tools.\(UUID().uuidString)"))
        clipboardManager = ClipboardManager(pasteboard: testPasteboard)
        appSettings = AppSettings(defaults: defaults)
        panelState = ClipboardPanelState()

        panel = ClipboardPanel(
            contentRect: NSRect(x: 100, y: 100, width: 400, height: 400),
            store: store,
            clipboardManager: clipboardManager,
            appSettings: appSettings,
            pasteTargetProcessIdentifier: 4321
        )

        dummyImage = makePNGImage()
    }

    override func tearDown() {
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
        super.tearDown()
    }

    private func makeView() -> ClipboardPanelView {
        ClipboardPanelView(
            store: store,
            clipboardManager: clipboardManager,
            appSettings: appSettings,
            pasteTargetProcessIdentifier: 4321,
            panel: panel,
            state: panelState
        )
    }

    private func makePNGData() -> Data {
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: 10,
            pixelsHigh: 10,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        )!
        return rep.representation(using: .png, properties: [:])!
    }

    private func makePNGImage(width: Int = 10, height: Int = 10) -> NSImage {
        let data = makePNGData()
        let image = NSImage(size: NSSize(width: width, height: height))
        image.addRepresentation(NSBitmapImageRep(data: data)!)
        return image
    }

    // MARK: - ClipboardScreenTool Tests

    func testClipboardScreenToolMetadata() {
        for tool in ClipboardScreenTool.allCases {
            XCTAssertEqual(tool.id, tool.rawValue)
            XCTAssertFalse(tool.systemImage.isEmpty)
            XCTAssertFalse(tool.help.isEmpty)
        }
    }

    func testClipboardScreenToolCaptureContentWithMockService() async {
        let expectedData = makePNGData()
        let mockService = ScreenCaptureService(
            contentRunner: { _, _ in expectedData },
            permissionChecker: { .proceed },
            onPermissionDenied: nil
        )

        for tool in ClipboardScreenTool.allCases {
            let result = await tool.captureContent(service: mockService)
            XCTAssertNotNil(result)
            XCTAssertEqual(result?.data, expectedData)
        }
    }

    func testClipboardScreenToolOutputImageAndWindow() async throws {
        let capture = try (image: XCTUnwrap(dummyImage), data: Data([1, 2, 3]))

        let imageOutput = await ClipboardScreenTool.image.output(from: capture)
        if case let .image(img, data) = imageOutput {
            XCTAssertEqual(img, dummyImage)
            XCTAssertEqual(data, Data([1, 2, 3]))
        } else {
            XCTFail("Expected .image output for .image tool")
        }

        let windowOutput = await ClipboardScreenTool.window.output(from: capture)
        if case let .image(img, data) = windowOutput {
            XCTAssertEqual(img, dummyImage)
            XCTAssertEqual(data, Data([1, 2, 3]))
        } else {
            XCTFail("Expected .image output for .window tool")
        }
    }

    func testClipboardScreenToolOutputQRAndOCR() async throws {
        let capture = try (image: XCTUnwrap(dummyImage), data: nil as Data?)

        // QR with valid text
        let qrSuccess = await ClipboardScreenTool.qr.output(from: capture, recognizeQR: { _ in "https://example.com" })
        if case let .text(txt) = qrSuccess {
            XCTAssertEqual(txt, "https://example.com")
        } else {
            XCTFail("Expected text output for QR")
        }

        // QR with nil or whitespace
        let qrFail = await ClipboardScreenTool.qr.output(from: capture, recognizeQR: { _ in "   \n" })
        XCTAssertNil(qrFail)

        // OCR with valid text
        let ocrSuccess = await ClipboardScreenTool.ocr.output(from: capture, recognizeOCR: { _ in "Recognized Text" })
        if case let .text(txt) = ocrSuccess {
            XCTAssertEqual(txt, "Recognized Text")
        } else {
            XCTFail("Expected text output for OCR")
        }

        // OCR with nil or empty
        let ocrFail = await ClipboardScreenTool.ocr.output(from: capture, recognizeOCR: { _ in "" })
        XCTAssertNil(ocrFail)
    }

    // MARK: - ClipboardPanelScreenTools Tests

    func testSaveScreenToolOutputTextAndImage() {
        let view = makeView()

        view.saveScreenToolOutput(.text("Saved OCR Note"))
        XCTAssertEqual(testPasteboard.string(forType: .string), "Saved OCR Note")
        XCTAssertTrue(store.items.contains { $0.preview == "Saved OCR Note" })

        let testImg = makePNGImage()
        view.saveScreenToolOutput(.image(testImg, Data([9, 8, 7])))
        XCTAssertTrue(store.items.contains { $0.kind == .image })
    }

    func testRunScreenToolEarlyReturnWhenAlreadyActive() {
        let view = makeView()
        panelState.activeScreenTool = .image

        view.runScreenTool(.ocr)
        XCTAssertEqual(panelState.activeScreenTool, .image, "Active screen tool should not change when already running")
    }

    func testRunScreenToolWhenCaptureFails() async {
        let view = makeView()

        let expectation = expectation(description: "capture fails and restores panel")
        view.runScreenTool(
            .ocr,
            capture: { _ in
                nil
            },
            skipInteractiveWait: true
        )

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            XCTAssertNil(self.panelState.activeScreenTool)
            XCTAssertFalse(self.panel.isDismissalSuspended)
            expectation.fulfill()
        }

        await fulfillment(of: [expectation], timeout: 0.15)
    }

    func testRunScreenToolWhenOutputFails() async throws {
        let view = makeView()
        let localImage = try XCTUnwrap(dummyImage)

        let expectation = expectation(description: "output resolution fails")
        view.runScreenTool(
            .ocr,
            capture: { _ in
                (localImage, nil)
            },
            outputResolver: { _, _ in
                nil
            },
            skipInteractiveWait: true
        )

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            XCTAssertNil(self.panelState.activeScreenTool)
            XCTAssertFalse(self.panel.isDismissalSuspended)
            expectation.fulfill()
        }

        await fulfillment(of: [expectation], timeout: 0.15)
    }

    func testRunScreenToolSuccessSavesOutputAndResetsActiveTool() async throws {
        let view = makeView()
        let localImage = try XCTUnwrap(dummyImage)

        let expectation = expectation(description: "capture succeeds")
        view.runScreenTool(
            .qr,
            capture: { _ in
                (localImage, nil)
            },
            outputResolver: { _, _ in
                .text("QR Result 123")
            },
            skipInteractiveWait: true
        )

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            XCTAssertNil(self.panelState.activeScreenTool)
            XCTAssertEqual(self.testPasteboard.string(forType: .string), "QR Result 123")
            XCTAssertFalse(self.panel.isDismissalSuspended)
            expectation.fulfill()
        }

        await fulfillment(of: [expectation], timeout: 0.15)
    }
}
