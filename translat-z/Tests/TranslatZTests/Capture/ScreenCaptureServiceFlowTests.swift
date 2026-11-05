import AppKit
import XCTest

/// Additional flow tests for ScreenCaptureService covering paths not in existing tests:
/// - nil data from contentRunner returns nil from each capture method
/// - .proceed decision runs the capture and returns image when data is valid
/// - .denied calls onPermissionDenied exactly once and returns nil
/// - .promptShownWaitForUser does NOT call onPermissionDenied and returns nil
/// - argument arrays for each capture method (prefix/options wiring)
/// - window content prefix gets "-Window" appended
/// - temporary URL passed to contentRunner ends with .png
/// - success path of captureWindowContent and captureScreenRegionContent returns both image and data
final class ScreenCaptureServiceFlowTests: XCTestCase {
    // MARK: - nil data from runner

    @MainActor
    func testCaptureScreenRegionImageReturnsNilWhenRunnerReturnsNil() async {
        let service = makeService(runner: { _, _ in nil })
        let result = await service.captureScreenRegionImage()
        XCTAssertNil(result)
    }

    @MainActor
    func testCaptureScreenRegionContentReturnsNilWhenRunnerReturnsNil() async {
        let service = makeService(runner: { _, _ in nil })
        let result = await service.captureScreenRegionContent(prefix: "T")
        XCTAssertNil(result)
    }

    @MainActor
    func testCaptureWindowContentReturnsNilWhenRunnerReturnsNil() async {
        let service = makeService(runner: { _, _ in nil })
        let result = await service.captureWindowContent(prefix: "T")
        XCTAssertNil(result)
    }

    // MARK: - non-image data returns nil

    @MainActor
    func testCaptureScreenRegionImageReturnsNilWhenDataIsNotAnImage() async {
        let service = makeService(runner: { _, _ in Data("not an image".utf8) })
        let result = await service.captureScreenRegionImage()
        XCTAssertNil(result)
    }

    // MARK: - .proceed path with valid data

    @MainActor
    func testCaptureScreenRegionImageReturnImageWhenProceedAndValidData() async {
        let service = makeService(runner: { _, _ in Self.makePNGData() })
        let result = await service.captureScreenRegionImage()
        XCTAssertNotNil(result)
    }

    @MainActor
    func testCaptureScreenRegionContentReturnsBothImageAndData() async {
        let pngData = Self.makePNGData()
        let service = makeService(runner: { _, _ in pngData })
        let result = await service.captureScreenRegionContent(prefix: "Prefix")
        XCTAssertNotNil(result?.image)
        XCTAssertEqual(result?.data, pngData)
    }

    @MainActor
    func testCaptureWindowContentReturnsBothImageAndData() async {
        let pngData = Self.makePNGData()
        let service = makeService(runner: { _, _ in pngData })
        let result = await service.captureWindowContent(prefix: "Win")
        XCTAssertNotNil(result?.image)
        XCTAssertEqual(result?.data, pngData)
    }

    // MARK: - argument arrays

    @MainActor
    func testScreenRegionImageOptionsAreCorrect() {
        XCTAssertEqual(ScreenCaptureService.screenRegionImageOptions, ["-i"])
    }

    @MainActor
    func testScreenRegionContentOptionsAreCorrect() {
        XCTAssertEqual(ScreenCaptureService.screenRegionContentOptions, ["-i", "-x"])
    }

    @MainActor
    func testWindowContentOptionsAreCorrect() {
        XCTAssertEqual(ScreenCaptureService.windowContentOptions, ["-i", "-w", "-x"])
    }

    @MainActor
    func testCaptureWindowContentAppendsWindowToPrefix() async {
        var capturedArgs: [String] = []
        let service = makeService(runner: { args, _ in
            capturedArgs = args
            return Self.makePNGData()
        })
        _ = await service.captureWindowContent(prefix: "MyPrefix")
        // The path argument should contain the -Window suffix
        let pathArg = capturedArgs.last ?? ""
        XCTAssertTrue(pathArg.contains("MyPrefix-Window"), "Expected path to contain 'MyPrefix-Window', got: \(pathArg)")
    }

    @MainActor
    func testCaptureScreenRegionContentPrefixIsPassedThrough() async {
        var capturedArgs: [String] = []
        let service = makeService(runner: { args, _ in
            capturedArgs = args
            return Self.makePNGData()
        })
        _ = await service.captureScreenRegionContent(prefix: "OCR-Custom")
        let pathArg = capturedArgs.last ?? ""
        XCTAssertTrue(pathArg.contains("OCR-Custom"), "Expected path to contain 'OCR-Custom', got: \(pathArg)")
    }

    @MainActor
    func testTemporaryURLPassedToRunnerHasPNGExtension() async {
        var receivedURL: URL?
        let service = makeService(runner: { _, url in
            receivedURL = url
            return Self.makePNGData()
        })
        _ = await service.captureScreenRegionImage()
        XCTAssertEqual(receivedURL?.pathExtension, "png")
    }

    // MARK: - .denied path

    @MainActor
    func testDeniedDecisionCallsOnPermissionDeniedExactlyOnce() async {
        var deniedCount = 0
        let service = ScreenCaptureService(
            contentRunner: { _, _ in Self.makePNGData() },
            permissionChecker: { .denied },
            onPermissionDenied: { deniedCount += 1 }
        )
        _ = await service.captureScreenRegionImage()
        XCTAssertEqual(deniedCount, 1)
    }

    @MainActor
    func testDeniedDecisionReturnsNilAndDoesNotRunCapture() async {
        var runnerCalled = false
        var deniedCount = 0
        let service = ScreenCaptureService(
            contentRunner: { _, _ in runnerCalled = true; return Self.makePNGData() },
            permissionChecker: { .denied },
            onPermissionDenied: { deniedCount += 1 }
        )
        let result = await service.captureScreenRegionImage()
        XCTAssertNil(result)
        XCTAssertFalse(runnerCalled)
        XCTAssertEqual(deniedCount, 1)
    }

    @MainActor
    func testDeniedOnWindowContentCallsDeniedHandler() async {
        var deniedCount = 0
        let service = ScreenCaptureService(
            contentRunner: { _, _ in nil },
            permissionChecker: { .denied },
            onPermissionDenied: { deniedCount += 1 }
        )
        _ = await service.captureWindowContent(prefix: "Win")
        XCTAssertEqual(deniedCount, 1)
    }

    @MainActor
    func testDeniedOnScreenRegionContentCallsDeniedHandler() async {
        var deniedCount = 0
        let service = ScreenCaptureService(
            contentRunner: { _, _ in nil },
            permissionChecker: { .denied },
            onPermissionDenied: { deniedCount += 1 }
        )
        _ = await service.captureScreenRegionContent(prefix: "OCR")
        XCTAssertEqual(deniedCount, 1)
    }

    // MARK: - .promptShownWaitForUser path

    @MainActor
    func testPromptShownDecisionDoesNotCallDeniedHandler() async {
        var deniedCount = 0
        var runnerCalled = false
        let service = ScreenCaptureService(
            contentRunner: { _, _ in runnerCalled = true; return Self.makePNGData() },
            permissionChecker: { .promptShownWaitForUser },
            onPermissionDenied: { deniedCount += 1 }
        )
        let result = await service.captureScreenRegionImage()
        XCTAssertNil(result)
        XCTAssertFalse(runnerCalled)
        XCTAssertEqual(deniedCount, 0)
    }

    @MainActor
    func testPromptShownDecisionOnWindowContentReturnsNil() async {
        let service = ScreenCaptureService(
            contentRunner: { _, _ in nil },
            permissionChecker: { .promptShownWaitForUser },
            onPermissionDenied: nil
        )
        let result = await service.captureWindowContent(prefix: "W")
        XCTAssertNil(result)
    }

    // MARK: - nil onPermissionDenied (no crash)

    @MainActor
    func testDeniedWithNilHandlerDoesNotCrash() async {
        let service = ScreenCaptureService(
            contentRunner: { _, _ in Self.makePNGData() },
            permissionChecker: { .denied },
            onPermissionDenied: nil
        )
        let result = await service.captureScreenRegionImage()
        XCTAssertNil(result)
    }

    // MARK: - convenience Bool permissionChecker init

    @MainActor
    func testConvenienceBoolPermissionCheckerTrueRunsCapture() async {
        var runnerCalled = false
        let service = ScreenCaptureService(
            contentRunner: { _, _ in runnerCalled = true; return Self.makePNGData() },
            permissionChecker: { true }
        )
        let result = await service.captureScreenRegionImage()
        XCTAssertNotNil(result)
        XCTAssertTrue(runnerCalled)
    }

    @MainActor
    func testConvenienceBoolPermissionCheckerFalseDoesNotRunCapture() async {
        var runnerCalled = false
        let service = ScreenCaptureService(
            contentRunner: { _, _ in runnerCalled = true; return Self.makePNGData() },
            permissionChecker: { false }
        )
        let result = await service.captureScreenRegionImage()
        XCTAssertNil(result)
        XCTAssertFalse(runnerCalled)
    }

    // MARK: - Helpers

    @MainActor
    private func makeService(
        runner: @escaping ScreenCaptureContentRunner
    ) -> ScreenCaptureService {
        ScreenCaptureService(
            contentRunner: runner,
            permissionChecker: { .proceed },
            onPermissionDenied: nil
        )
    }

    static func makePNGData() -> Data? {
        let image = NSImage(size: NSSize(width: 2, height: 2))
        image.lockFocus()
        NSColor.systemRed.setFill()
        NSRect(x: 0, y: 0, width: 2, height: 2).fill()
        image.unlockFocus()
        guard let tiff = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff)
        else { return nil }
        return bitmap.representation(using: .png, properties: [:])
    }
}
