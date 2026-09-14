import Testing
import AppKit
@testable import AppzUI
import AppzFoundation

@Suite("AppzUI Tests")
struct AppzUITests {
    @Test
    func testPanelFrameClampingCalculation() {
        let frame = PanelFrameClamping.clampedFrame(
            size: NSSize(width: 200, height: 100),
            near: NSPoint(x: 500, y: 500)
        )
        #expect(frame.width == 200)
        #expect(frame.height == 100)
    }

    @Test
    func testPanelMetricsDefaults() {
        #expect(AppzPanelMetrics.standardPopupWidth == 360)
        #expect(AppzPanelMetrics.standardPopupHeight == 480)
        #expect(AppzPanelMetrics.permissionWindowWidth == 520)
        #expect(AppzPanelMetrics.shortcutRecorderWidth == 360)
    }
}
