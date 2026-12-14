import AppKit
import AppzClipboard
import SwiftUI
import XCTest

@MainActor
final class ClipboardPanelAppKitToolsAndBatchTests: XCTestCase {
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
        harness = ClipboardPanelHarness(label: "tools", pasteTargetProcessIdentifier: 4321)
    }

    override func tearDown() {
        harness.tearDown()
        harness = nil
        super.tearDown()
    }

    private func makeView() -> ClipboardPanelView {
        harness.makeView()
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
        let expectedData = TestHelpers.makePNGData()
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

        let testImg = TestHelpers.makePNGImage()
        view.saveScreenToolOutput(.image(testImg, Data([9, 8, 7])))
        XCTAssertTrue(store.items.contains { $0.kind == .image })
    }

    func testRunScreenToolEarlyReturnWhenAlreadyActive() {
        let view = makeView()
        panelState.activeScreenTool = .image

        view.runScreenTool(.ocr)
        XCTAssertEqual(panelState.activeScreenTool, .image, "Active screen tool should not change when already running")
    }

    func testRunScreenToolWhenCaptureFails() {
        let view = makeView()

        view.runScreenTool(
            .ocr,
            capture: { _ in
                nil
            },
            skipInteractiveWait: true
        )

        let done = TestHelpers.waitUntil {
            self.panelState.activeScreenTool == nil && !self.panel.isDismissalSuspended
        }
        XCTAssertTrue(done, "Capture failure should restore activeScreenTool and dismissal suspension")
        XCTAssertNil(panelState.activeScreenTool)
        XCTAssertFalse(panel.isDismissalSuspended)
    }

    func testRunScreenToolWhenOutputFails() throws {
        let view = makeView()
        let localImage = try XCTUnwrap(dummyImage)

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

        let done = TestHelpers.waitUntil {
            self.panelState.activeScreenTool == nil && !self.panel.isDismissalSuspended
        }
        XCTAssertTrue(done, "Output resolution failure should restore activeScreenTool and dismissal suspension")
        XCTAssertNil(panelState.activeScreenTool)
        XCTAssertFalse(panel.isDismissalSuspended)
    }

    func testRunScreenToolSuccessSavesOutputAndResetsActiveTool() throws {
        let view = makeView()
        let localImage = try XCTUnwrap(dummyImage)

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

        let done = TestHelpers.waitUntil {
            self.panelState.activeScreenTool == nil && self.testPasteboard.string(forType: .string) == "QR Result 123"
        }
        XCTAssertTrue(done, "Screen tool should save output and reset active tool")
        XCTAssertNil(panelState.activeScreenTool)
        XCTAssertEqual(testPasteboard.string(forType: .string), "QR Result 123")
        XCTAssertFalse(panel.isDismissalSuspended)
    }
}
