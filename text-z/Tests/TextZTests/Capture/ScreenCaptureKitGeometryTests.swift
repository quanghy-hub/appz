import CoreGraphics
import Testing

@Suite("ScreenCaptureKit geometry")
@MainActor
struct ScreenCaptureKitGeometryTests {
    @Test
    func pixelRectScalesRetinaSelection() {
        // 5K Retina: 5120x2880 image for a 2560x1440-point display.
        let rect = ScreenCaptureKitCapture.pixelRect(
            forSelectionPoints: CGRect(x: 100, y: 100, width: 200, height: 100),
            displayFrame: CGRect(x: 0, y: 0, width: 2560, height: 1440),
            imageSize: CGSize(width: 5120, height: 2880)
        )
        // y flips: bottom-based 100...200pt becomes top-based (1440-200)*2.
        #expect(rect == CGRect(x: 200, y: 2480, width: 400, height: 200))
    }

    @Test
    func pixelRectScalesNonRetinaSelection() {
        let rect = ScreenCaptureKitCapture.pixelRect(
            forSelectionPoints: CGRect(x: 10, y: 20, width: 100, height: 50),
            displayFrame: CGRect(x: 0, y: 0, width: 1920, height: 1080),
            imageSize: CGSize(width: 1920, height: 1080)
        )
        #expect(rect == CGRect(x: 10, y: 1010, width: 100, height: 50))
    }

    @Test
    func pixelRectAccountsForDisplayOrigin() {
        // Secondary display offset by (2560, 0) in AppKit global coordinates.
        let rect = ScreenCaptureKitCapture.pixelRect(
            forSelectionPoints: CGRect(x: 2660, y: 0, width: 100, height: 100),
            displayFrame: CGRect(x: 2560, y: 0, width: 1920, height: 1080),
            imageSize: CGSize(width: 1920, height: 1080)
        )
        #expect(rect == CGRect(x: 100, y: 980, width: 100, height: 100))
    }

    @Test
    func pixelRectClampsToImageBounds() {
        let rect = ScreenCaptureKitCapture.pixelRect(
            forSelectionPoints: CGRect(x: 1800, y: 1000, width: 500, height: 500),
            displayFrame: CGRect(x: 0, y: 0, width: 1920, height: 1080),
            imageSize: CGSize(width: 1920, height: 1080)
        )
        #expect(rect.minX >= 0)
        #expect(rect.maxX <= 1920)
        #expect(rect.minY >= 0)
        #expect(rect.maxY <= 1080)
        #expect(rect.width > 0)
    }

    @Test
    func pixelRectEmptyForDegenerateDisplay() {
        let rect = ScreenCaptureKitCapture.pixelRect(
            forSelectionPoints: CGRect(x: 0, y: 0, width: 10, height: 10),
            displayFrame: .zero,
            imageSize: CGSize(width: 100, height: 100)
        )
        #expect(rect == .zero)
    }

    @Test
    func highlightRectFlipsTopLeftFrameToLocalAppKit() {
        // Window at top-left (100, 34, 800x600) on a 1710x1107 primary:
        // AppKit y = 1107 - (34 + 600) = 473.
        let rect = ScreenCaptureKitCapture.highlightRect(
            forWindowFrame: CGRect(x: 100, y: 34, width: 800, height: 600),
            screenFrame: CGRect(x: 0, y: 0, width: 1710, height: 1107),
            primaryHeight: 1107
        )
        #expect(rect == CGRect(x: 100, y: 473, width: 800, height: 600))
    }

    @Test
    func highlightRectOffsetsForSecondaryDisplay() {
        // Secondary display at AppKit origin (1710, 0): local x = global - 1710.
        let rect = ScreenCaptureKitCapture.highlightRect(
            forWindowFrame: CGRect(x: 1810, y: 0, width: 800, height: 600),
            screenFrame: CGRect(x: 1710, y: 0, width: 1920, height: 1080),
            primaryHeight: 1107
        )
        #expect(rect == CGRect(x: 100, y: 507, width: 800, height: 600))
    }
}
