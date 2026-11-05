import AppKit
@testable import TranslatZ
import XCTest

final class UIDebugCaptureSourceTests: XCTestCase {
    func testTitlesAndImages() {
        let region = UIDebugCaptureSource.region
        XCTAssertEqual(region.menuTitle, "AI UI Debug")
        XCTAssertEqual(region.toolbarTitle, "Capture UI")
        XCTAssertEqual(region.systemImage, "camera.viewfinder")

        let window = UIDebugCaptureSource.window
        XCTAssertEqual(window.menuTitle, "AI UI Debug Window")
        XCTAssertEqual(window.toolbarTitle, "Capture Window")
        XCTAssertEqual(window.systemImage, "rectangle.inset.filled.and.person.filled")
    }

    private final class PrefixCapture: @unchecked Sendable {
        var prefix: String?
    }

    func testCaptureContentDispatchesToInjectedRegionHandler() async {
        let expectedImage = NSImage(size: NSSize(width: 50, height: 50))
        let expectedData = Data([1, 2, 3])

        let recorder = PrefixCapture()
        let mockRegionCapture: UIDebugCaptureSource.CaptureHandler = { prefix in
            recorder.prefix = prefix
            return (expectedImage, expectedData)
        }

        let result = await UIDebugCaptureSource.region.captureContent(
            regionCapture: mockRegionCapture,
            windowCapture: { _ in
                XCTFail("Window capture should not be invoked for region source")
                return nil
            }
        )

        XCTAssertEqual(recorder.prefix, "TranslatZ-UIDebug")
        XCTAssertNotNil(result)
        XCTAssertEqual(result?.image.size, expectedImage.size)
        XCTAssertEqual(result?.data, expectedData)
    }

    func testCaptureContentDispatchesToInjectedWindowHandler() async {
        let expectedImage = NSImage(size: NSSize(width: 80, height: 60))
        let expectedData = Data([4, 5, 6, 7])

        let recorder = PrefixCapture()
        let mockWindowCapture: UIDebugCaptureSource.CaptureHandler = { prefix in
            recorder.prefix = prefix
            return (expectedImage, expectedData)
        }

        let result = await UIDebugCaptureSource.window.captureContent(
            regionCapture: { _ in
                XCTFail("Region capture should not be invoked for window source")
                return nil
            },
            windowCapture: mockWindowCapture
        )

        XCTAssertEqual(recorder.prefix, "TranslatZ-UIDebug")
        XCTAssertNotNil(result)
        XCTAssertEqual(result?.image.size, expectedImage.size)
        XCTAssertEqual(result?.data, expectedData)
    }

    func testCaptureContentReturnsNilWhenHandlerReturnsNil() async {
        let result = await UIDebugCaptureSource.region.captureContent(
            regionCapture: { _ in nil },
            windowCapture: { _ in nil }
        )
        XCTAssertNil(result)
    }
}
