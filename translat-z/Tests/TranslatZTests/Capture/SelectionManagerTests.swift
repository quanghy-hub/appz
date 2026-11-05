import AppKit
@testable import TranslatZ
import XCTest

private final class TimeBox: @unchecked Sendable {
    private let lock = NSLock()
    private var offset: TimeInterval = 0

    func advance(by seconds: TimeInterval) {
        lock.lock()
        defer { lock.unlock() }
        offset += seconds
    }

    func now() -> Date {
        lock.lock()
        defer { lock.unlock() }
        return Date(timeIntervalSince1970: offset)
    }
}

@MainActor
final class SelectionManagerTests: XCTestCase {
    private var testPasteboard: NSPasteboard!

    override func setUp() {
        super.setUp()
        testPasteboard = NSPasteboard(name: NSPasteboard.Name("TranslatZTests.SelectionManager.\(UUID().uuidString)"))
        testPasteboard.clearContents()
    }

    override func tearDown() {
        testPasteboard.releaseGlobally()
        testPasteboard = nil
        super.tearDown()
    }

    func testCopyFallbackRestoresPasteboardOnSuccess() async {
        testPasteboard.setString("UserOriginalContent", forType: .string)
        XCTAssertEqual(testPasteboard.string(forType: .string), "UserOriginalContent")

        let selection = await SelectionManager.captureSelection(
            pasteboard: testPasteboard,
            sourceProcessIdentifier: { 42 },
            accessibilityCapture: { nil },
            copySimulator: { [weak testPasteboard] in
                guard let pb = testPasteboard else { return }
                pb.clearContents()
                pb.setString("CopiedSelectionText", forType: .string)
            },
            sleeper: { _ in }
        )

        guard case let .text(capturedText)? = selection?.kind else {
            XCTFail("Expected captured text")
            return
        }
        XCTAssertEqual(capturedText, "CopiedSelectionText")
        XCTAssertEqual(selection?.sourceProcessIdentifier, 42)

        // Verify pasteboard was restored to the snapshot
        XCTAssertEqual(testPasteboard.string(forType: .string), "UserOriginalContent")
    }

    func testCopyFallbackRestoresPasteboardOnEmptySelection() async {
        testPasteboard.setString("UserOriginalContent", forType: .string)

        let timeBox = TimeBox()
        let selection = await SelectionManager.captureSelection(
            pasteboard: testPasteboard,
            sourceProcessIdentifier: { 42 },
            accessibilityCapture: { nil },
            copySimulator: {
                // Do not put anything on pasteboard
            },
            sleeper: { _ in
                timeBox.advance(by: 1.0) // Advance clock so wait loop finishes
            },
            clock: { timeBox.now() }
        )

        XCTAssertNil(selection)
        // Verify pasteboard was restored to original
        XCTAssertEqual(testPasteboard.string(forType: .string), "UserOriginalContent")
    }

    func testCopyFallbackRestoresPasteboardOnCancellation() async {
        testPasteboard.setString("UserOriginalContent", forType: .string)

        let selection = await SelectionManager.captureSelection(
            pasteboard: testPasteboard,
            sourceProcessIdentifier: { 42 },
            accessibilityCapture: { nil },
            copySimulator: { [weak testPasteboard] in
                guard let pb = testPasteboard else { return }
                pb.clearContents()
                pb.setString("TransientData", forType: .string)
            },
            sleeper: { _ in
                throw CancellationError()
            }
        )

        XCTAssertNil(selection)
        // Verify pasteboard was restored despite cancellation
        XCTAssertEqual(testPasteboard.string(forType: .string), "UserOriginalContent")
    }

    func testCaptureSelectionViaAccessibilityFastPath() async {
        let selection = await SelectionManager.captureSelection(
            pasteboard: testPasteboard,
            sourceProcessIdentifier: { 101 },
            accessibilityCapture: {
                AccessibilityTextSelection(text: "AccessibilityText", processIdentifier: 101, selectedRangeLength: 17)
            }
        )

        guard case let .text(text)? = selection?.kind else {
            XCTFail("Expected captured text")
            return
        }
        XCTAssertEqual(text, "AccessibilityText")
        XCTAssertEqual(selection?.sourceProcessIdentifier, 101)
    }

    func testCaptureSelectionViaImageCopyFallback() async {
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: 10,
            pixelsHigh: 10,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 40,
            bitsPerPixel: 32
        ), let pngData = rep.representation(using: .png, properties: [:]) else {
            XCTFail("Could not create png data")
            return
        }

        let selection = await SelectionManager.captureSelection(
            pasteboard: testPasteboard,
            sourceProcessIdentifier: { 202 },
            accessibilityCapture: { nil },
            copySimulator: { [weak testPasteboard] in
                guard let pb = testPasteboard else { return }
                pb.clearContents()
                pb.setData(pngData, forType: .png)
            },
            sleeper: { _ in }
        )

        guard case let .image(capturedImg, capturedData)? = selection?.kind else {
            XCTFail("Expected captured image")
            return
        }
        XCTAssertNotNil(capturedImg)
        XCTAssertNotNil(capturedData)
        XCTAssertEqual(selection?.sourceProcessIdentifier, 202)
    }

    func testCaptureSelectedTextHelper() async {
        let textResult = await SelectionManager.captureSelectedText(
            pasteboard: testPasteboard,
            sourceProcessIdentifier: { 303 },
            accessibilityCapture: {
                AccessibilityTextSelection(text: "Extracted", processIdentifier: 303, selectedRangeLength: 9)
            }
        )
        XCTAssertEqual(textResult, "Extracted")

        let nonTextResult = await SelectionManager.captureSelectedText(
            pasteboard: testPasteboard,
            sourceProcessIdentifier: { 303 },
            accessibilityCapture: { nil },
            copySimulator: {},
            sleeper: { _ in throw CancellationError() }
        )
        XCTAssertNil(nonTextResult)
    }

    func testCaptureAccessibilityHelpers() {
        _ = SelectionManager.captureTextSelectionWithAccessibility(requireSelectedRange: false)
        _ = SelectionManager.captureSelectedTextWithAccessibility(requireSelectedRange: false)
    }

    func testCopyTextAndCopyImage() {
        SelectionManager.copyText("TestCopy", pasteboard: testPasteboard)
        XCTAssertEqual(testPasteboard.string(forType: .string), "TestCopy")

        let image = NSImage(size: NSSize(width: 5, height: 5))
        let sampleData = Data([0x01, 0x02, 0x03])
        SelectionManager.copyImage(image, data: sampleData, pasteboard: testPasteboard)
        XCTAssertEqual(testPasteboard.data(forType: .png), sampleData)

        SelectionManager.copyImage(image, data: nil, pasteboard: testPasteboard)
        XCTAssertNotNil(testPasteboard.pasteboardItems)
    }

    func testPasteHelpersWithFakes() {
        var activatedApp: NSRunningApplication?
        var pasteSimulated = false
        var movePasteSimulated = false
        let immediateScheduler: @MainActor (TimeInterval, @escaping () -> Void) -> Void = { _, work in
            work()
        }

        SelectionManager.pasteText(
            "HelloPaste",
            into: ProcessInfo.processInfo.processIdentifier,
            pasteboard: testPasteboard,
            activator: { activatedApp = $0 },
            pasteSimulator: { pasteSimulated = true },
            asyncScheduler: immediateScheduler
        )

        XCTAssertEqual(testPasteboard.string(forType: .string), "HelloPaste")
        XCTAssertEqual(activatedApp?.processIdentifier, ProcessInfo.processInfo.processIdentifier)
        XCTAssertTrue(pasteSimulated)

        pasteSimulated = false
        SelectionManager.pasteClipboard(
            into: ProcessInfo.processInfo.processIdentifier,
            activator: { _ in },
            pasteSimulator: { pasteSimulated = true },
            asyncScheduler: immediateScheduler
        )
        XCTAssertTrue(pasteSimulated)

        movePasteSimulated = false
        SelectionManager.pasteClipboardAsMove(
            into: ProcessInfo.processInfo.processIdentifier,
            activator: { _ in },
            movePasteSimulator: { movePasteSimulated = true },
            asyncScheduler: immediateScheduler
        )
        XCTAssertTrue(movePasteSimulated)

        pasteSimulated = false
        SelectionManager.pasteClipboard(
            into: nil,
            pasteSimulator: { pasteSimulated = true },
            asyncScheduler: immediateScheduler
        )
        XCTAssertTrue(pasteSimulated)

        movePasteSimulated = false
        SelectionManager.pasteClipboardAsMove(
            into: nil,
            movePasteSimulator: { movePasteSimulated = true },
            asyncScheduler: immediateScheduler
        )
        XCTAssertTrue(movePasteSimulated)
    }

    func testAccessibilityTextSelectionRangeConfirmed() {
        let selectionWithRange = AccessibilityTextSelection(text: "abc", processIdentifier: 1, selectedRangeLength: 3)
        XCTAssertTrue(selectionWithRange.hasConfirmedSelectedRange)

        let selectionZeroRange = AccessibilityTextSelection(text: "abc", processIdentifier: 1, selectedRangeLength: 0)
        XCTAssertFalse(selectionZeroRange.hasConfirmedSelectedRange)

        let selectionNilRange = AccessibilityTextSelection(text: "abc", processIdentifier: 1, selectedRangeLength: nil)
        XCTAssertFalse(selectionNilRange.hasConfirmedSelectedRange)
    }

    func testActivationFunctionInvoked() {
        var activationCalledWith: NSRunningApplication?
        let mockApp = NSRunningApplication.current

        let originalActivator = SelectionManager.activateApp
        defer {
            SelectionManager.activateApp = originalActivator
        }

        SelectionManager.activateApp = { app in
            activationCalledWith = app
        }

        SelectionManager.activateApp(mockApp)
        XCTAssertEqual(activationCalledWith, mockApp)

        // Also exercise original default activator
        originalActivator(mockApp)
    }
}
