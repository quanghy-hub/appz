import AppKit
@testable import TranslatZ
import XCTest

final class ScreenCaptureServiceTests: XCTestCase {
    @MainActor
    func testScreenRegionContentUsesInteractiveSelectionArguments() async {
        var capturedArguments: [String] = []
        let service = makeService { arguments, _ in
            capturedArguments = arguments
            return Self.makePNGData()
        }

        let capture = await service.captureScreenRegionContent(prefix: "TranslatZ-Test")

        XCTAssertNotNil(capture?.image)
        XCTAssertEqual(Array(capturedArguments.prefix(2)), ["-i", "-x"])
        XCTAssertEqual(URL(fileURLWithPath: capturedArguments.last ?? "").pathExtension, "png")
    }

    @MainActor
    func testWindowContentUsesInteractiveWindowArguments() async {
        var capturedArguments: [String] = []
        let service = makeService { arguments, _ in
            capturedArguments = arguments
            return Self.makePNGData()
        }

        let capture = await service.captureWindowContent(prefix: "TranslatZ-Test")

        XCTAssertNotNil(capture?.image)
        XCTAssertEqual(Array(capturedArguments.prefix(3)), ["-i", "-w", "-x"])
        XCTAssertEqual(URL(fileURLWithPath: capturedArguments.last ?? "").pathExtension, "png")
    }

    @MainActor
    func testScreenRegionImageUsesInteractiveSelectionArguments() async {
        var capturedArguments: [String] = []
        let service = makeService { arguments, _ in
            capturedArguments = arguments
            return Self.makePNGData()
        }

        let image = await service.captureScreenRegionImage()

        XCTAssertNotNil(image)
        XCTAssertEqual(Array(capturedArguments.prefix(1)), ["-i"])
        XCTAssertEqual(URL(fileURLWithPath: capturedArguments.last ?? "").pathExtension, "png")
    }

    @MainActor
    func testCaptureDoesNotRunWhenScreenPermissionIsDenied() async {
        var didRunCapture = false
        let service = ScreenCaptureService(
            contentRunner: { _, _ in
                didRunCapture = true
                return Self.makePNGData()
            },
            permissionChecker: { false }
        )

        let image = await service.captureScreenRegionImage()

        XCTAssertNil(image)
        XCTAssertFalse(didRunCapture)
    }

    @MainActor
    private func makeService(
        runner: @escaping ScreenCaptureContentRunner
    ) -> ScreenCaptureService {
        ScreenCaptureService(
            contentRunner: runner,
            permissionChecker: { true }
        )
    }

    private static func makePNGData() -> Data? {
        let image = NSImage(size: NSSize(width: 2, height: 2))
        image.lockFocus()
        NSColor.systemBlue.setFill()
        NSRect(x: 0, y: 0, width: 2, height: 2).fill()
        image.unlockFocus()

        guard let tiff = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff)
        else {
            return nil
        }

        return bitmap.representation(using: .png, properties: [:])
    }
}
