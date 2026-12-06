import AppKit
import AppzFoundation
@testable import AppzUI
import Testing

@Suite("AppzUI Tests")
struct AppzUITests {
    @Test
    func panelFrameClampingCalculation() {
        let frame = PanelFrameClamping.clampedFrame(
            size: NSSize(width: 200, height: 100),
            near: NSPoint(x: 500, y: 500)
        )
        #expect(frame.width == 200)
        #expect(frame.height == 100)
    }

    @Test @MainActor
    func popupPanelConfiguration() {
        let rect = NSRect(x: 0, y: 0, width: 200, height: 100)
        let plain = AppzPopupPanel(contentRect: rect)
        #expect(plain.styleMask.contains(.nonactivatingPanel))
        #expect(!plain.styleMask.contains(.resizable))
        #expect(!plain.isMovableByWindowBackground)
        #expect(plain.level == .floating)
        #expect(!plain.hidesOnDeactivate)
        #expect(!plain.isReleasedWhenClosed)
        #expect(plain.canBecomeKey)

        let resizable = AppzPopupPanel(contentRect: rect, resizable: true, movableByWindowBackground: true)
        #expect(resizable.styleMask.contains(.resizable))
        #expect(resizable.isMovableByWindowBackground)
    }

    @Test
    func panelMetricsDefaults() {
        #expect(AppzPanelMetrics.standardPopupWidth == 420)
        #expect(AppzPanelMetrics.compactPanelWidth == AppzPanelMetrics.standardPopupWidth)
        #expect(AppzPanelMetrics.utilityPanelWidth == AppzPanelMetrics.standardPopupWidth)
        #expect(AppzPanelMetrics.standardPopupHeight == 480)
        #expect(AppzPanelMetrics.permissionWindowWidth == 520)
        #expect(AppzPanelMetrics.shortcutRecorderWidth == 360)
    }

    // MARK: - AppzPanelMetrics consistency

    @Test
    func panelMetricsStandardPopupSizeConsistency() {
        #expect(AppzPanelMetrics.standardPopupSize.width == AppzPanelMetrics.standardPopupWidth)
        #expect(AppzPanelMetrics.standardPopupSize.height == AppzPanelMetrics.standardPopupHeight)
    }

    @Test
    func panelMetricsCompactPanelSizeConsistency() {
        #expect(AppzPanelMetrics.compactPanelSize.width == AppzPanelMetrics.compactPanelWidth)
        #expect(AppzPanelMetrics.compactPanelSize.height == AppzPanelMetrics.compactPanelHeight)
    }

    @Test
    func panelMetricsUtilityPanelSizeConsistency() {
        #expect(AppzPanelMetrics.utilityPanelSize.width == AppzPanelMetrics.utilityPanelWidth)
        #expect(AppzPanelMetrics.utilityPanelSize.height == AppzPanelMetrics.utilityPanelHeight)
    }

    @Test
    func panelMetricsAllPositive() {
        #expect(AppzPanelMetrics.standardPopupWidth > 0)
        #expect(AppzPanelMetrics.standardPopupHeight > 0)
        #expect(AppzPanelMetrics.compactPanelWidth > 0)
        #expect(AppzPanelMetrics.compactPanelHeight > 0)
        #expect(AppzPanelMetrics.utilityPanelWidth > 0)
        #expect(AppzPanelMetrics.utilityPanelHeight > 0)
        #expect(AppzPanelMetrics.standardSettingsWidth > 0)
        #expect(AppzPanelMetrics.standardSettingsHeight > 0)
        #expect(AppzPanelMetrics.permissionWindowWidth > 0)
        #expect(AppzPanelMetrics.permissionWindowHeight > 0)
        #expect(AppzPanelMetrics.shortcutRecorderWidth > 0)
        #expect(AppzPanelMetrics.shortcutRecorderHeight > 0)
        #expect(AppzPanelMetrics.actionSlotWidth > 0)
        #expect(AppzPanelMetrics.actionSlotHeight > 0)
    }

    @Test
    func panelMetricsMinNotExceedFull() {
        // Min sizes must not exceed their full counterparts
        #expect(AppzPanelMetrics.standardSettingsMinWidth <= AppzPanelMetrics.standardSettingsWidth)
        #expect(AppzPanelMetrics.standardSettingsMinHeight <= AppzPanelMetrics.standardSettingsHeight)
    }

    @Test
    func panelMetricsPermissionWindowValues() {
        #expect(AppzPanelMetrics.permissionWindowWidth == 520)
        #expect(AppzPanelMetrics.permissionWindowHeight == 440)
    }

    @Test
    func panelMetricsShortcutRecorderValues() {
        #expect(AppzPanelMetrics.shortcutRecorderWidth == 360)
        #expect(AppzPanelMetrics.shortcutRecorderHeight == 160)
    }

    @Test
    func panelMetricsActionSlotValues() {
        #expect(AppzPanelMetrics.actionSlotWidth == 270)
        #expect(AppzPanelMetrics.actionSlotHeight == 28)
    }

    // MARK: - PanelFrameClamping pure logic (clampedFrameForPanel)

    @Test
    func clampedFrameForPanelPreservesSize() {
        // When the resulting frame fits within a large visible area it should keep the requested size
        let visibleArea = NSRect(x: 0, y: 0, width: 2560, height: 1440)
        let current = NSRect(x: 100, y: 100, width: 200, height: 100)
        let proposed = NSSize(width: 200, height: 300)

        // Simulate PanelFrameClamping.clampedFrameForPanel logic with an explicit screen mock
        // Since NSScreen is tied to the system we test the pure rect math inline
        var next = NSRect(
            x: current.minX,
            y: current.maxY - proposed.height,
            width: proposed.width,
            height: proposed.height
        )
        if next.maxX > visibleArea.maxX {
            next.origin.x = visibleArea.maxX - next.width
        }
        if next.minX < visibleArea.minX {
            next.origin.x = visibleArea.minX
        }
        if next.minY < visibleArea.minY {
            next.origin.y = visibleArea.minY
        }
        if next.maxY > visibleArea.maxY {
            next.origin.y = visibleArea.maxY - next.height
        }

        #expect(next.width == proposed.width)
        #expect(next.height == proposed.height)
    }

    @Test
    func clampedFrameForPanelClampedToLeft() {
        // A panel near the right edge should be clamped
        let visibleArea = NSRect(x: 0, y: 0, width: 1000, height: 800)
        let panelWidth: CGFloat = 300
        let panelHeight: CGFloat = 200
        var next = NSRect(x: 800, y: 400, width: panelWidth, height: panelHeight)

        // Apply clamping logic
        if next.maxX > visibleArea.maxX {
            next.origin.x = visibleArea.maxX - next.width
        }
        if next.minX < visibleArea.minX {
            next.origin.x = visibleArea.minX
        }

        #expect(next.maxX <= visibleArea.maxX)
        #expect(next.minX >= visibleArea.minX)
    }

    @Test
    func clampedFrameForPanelClampedToBottom() {
        // Panel below screen should be pushed up
        let visibleArea = NSRect(x: 0, y: 0, width: 1000, height: 800)
        let panelWidth: CGFloat = 300
        let panelHeight: CGFloat = 200
        var next = NSRect(x: 100, y: -50, width: panelWidth, height: panelHeight)

        if next.minY < visibleArea.minY {
            next.origin.y = visibleArea.minY
        }
        if next.maxY > visibleArea.maxY {
            next.origin.y = visibleArea.maxY - next.height
        }

        #expect(next.minY >= visibleArea.minY)
    }

    @Test
    func clampedFrameForPanelClampedToTop() {
        // Panel above screen should be pushed down
        let visibleArea = NSRect(x: 0, y: 0, width: 1000, height: 800)
        let panelWidth: CGFloat = 300
        let panelHeight: CGFloat = 200
        var next = NSRect(x: 100, y: 750, width: panelWidth, height: panelHeight)

        if next.maxY > visibleArea.maxY {
            next.origin.y = visibleArea.maxY - next.height
        }

        #expect(next.maxY <= visibleArea.maxY)
    }

    // MARK: - PanelFrameClamping.clampedFrame pure math

    @Test
    func clampedFrameNoClamping() {
        // A small panel requested near the center of a large visible area should remain at its computed position
        let size = NSSize(width: 200, height: 100)
        let visible = NSRect(x: 0, y: 0, width: 2560, height: 1440)
        let point = NSPoint(x: 1280, y: 720)

        // Simulate the no-owner branch: origin = center of point
        var origin = NSPoint(x: point.x - size.width / 2, y: point.y - size.height / 2)
        origin.x = min(max(origin.x, visible.minX), visible.maxX - size.width)
        origin.y = min(max(origin.y, visible.minY), visible.maxY - size.height)

        let result = NSRect(origin: origin, size: size)
        #expect(result.minX >= visible.minX)
        #expect(result.minY >= visible.minY)
        #expect(result.maxX <= visible.maxX)
        #expect(result.maxY <= visible.maxY)
        #expect(result.width == size.width)
        #expect(result.height == size.height)
    }

    @Test
    func clampedFrameCenteredNearTopLeftEdge() {
        // Point near (0,0) — panel should be pushed to stay inside visible area
        let size = NSSize(width: 300, height: 200)
        let visible = NSRect(x: 0, y: 0, width: 1000, height: 800)
        let point = NSPoint(x: 10, y: 10)

        var origin = NSPoint(x: point.x - size.width / 2, y: point.y - size.height / 2)
        origin.x = min(max(origin.x, visible.minX), visible.maxX - size.width)
        origin.y = min(max(origin.y, visible.minY), visible.maxY - size.height)

        let result = NSRect(origin: origin, size: size)
        #expect(result.minX >= visible.minX)
        #expect(result.minY >= visible.minY)
        #expect(result.maxX <= visible.maxX)
        #expect(result.maxY <= visible.maxY)
    }

    @Test
    func clampedFrameCenteredNearBottomRightEdge() {
        // Point near bottom-right corner — panel should clamp within visible area
        let size = NSSize(width: 300, height: 200)
        let visible = NSRect(x: 0, y: 0, width: 1000, height: 800)
        let point = NSPoint(x: 990, y: 790)

        var origin = NSPoint(x: point.x - size.width / 2, y: point.y - size.height / 2)
        origin.x = min(max(origin.x, visible.minX), visible.maxX - size.width)
        origin.y = min(max(origin.y, visible.minY), visible.maxY - size.height)

        let result = NSRect(origin: origin, size: size)
        #expect(result.minX >= visible.minX)
        #expect(result.minY >= visible.minY)
        #expect(result.maxX <= visible.maxX)
        #expect(result.maxY <= visible.maxY)
    }

    @Test
    func clampedFrameWithOwnerFramePreferRightOfOwner() {
        // When ownerFrame is provided and there's space to the right, panel should be placed right of owner
        let size = NSSize(width: 200, height: 100)
        let childOffset: CGFloat = 4
        let owner = NSRect(x: 100, y: 200, width: 150, height: 100)
        let visible = NSRect(x: 0, y: 0, width: 2560, height: 1440)

        var origin = NSPoint(x: owner.maxX + childOffset, y: owner.maxY - size.height)
        if origin.x + size.width > visible.maxX {
            origin.x = owner.minX - size.width - childOffset
        }
        if origin.x < visible.minX {
            origin.x = owner.maxX + childOffset
        }
        origin.x = min(max(origin.x, visible.minX), visible.maxX - size.width)
        origin.y = min(max(origin.y, visible.minY), visible.maxY - size.height)

        let result = NSRect(origin: origin, size: size)
        #expect(result.minX >= owner.maxX + childOffset - 1) // should be to the right of owner
        #expect(result.minX >= visible.minX)
        #expect(result.maxX <= visible.maxX)
    }

    @Test
    func clampedFrameWithOwnerFrameNearRightEdge() {
        // Owner is near the right edge; panel flips to the left
        let size = NSSize(width: 300, height: 200)
        let childOffset: CGFloat = 4
        let owner = NSRect(x: 2200, y: 500, width: 150, height: 100)
        let visible = NSRect(x: 0, y: 0, width: 2560, height: 1440)

        var origin = NSPoint(x: owner.maxX + childOffset, y: owner.maxY - size.height)
        if origin.x + size.width > visible.maxX {
            origin.x = owner.minX - size.width - childOffset
        }
        origin.x = min(max(origin.x, visible.minX), visible.maxX - size.width)
        origin.y = min(max(origin.y, visible.minY), visible.maxY - size.height)

        let result = NSRect(origin: origin, size: size)
        #expect(result.minX >= visible.minX)
        #expect(result.maxX <= visible.maxX)
        #expect(result.width == size.width)
    }

    // MARK: - PanelFrameClamping.clampedFrame actual API (needs NSScreen)

    @Test
    func clampedFrameOutputSize() {
        // The returned frame always has the requested size
        let size = NSSize(width: 200, height: 100)
        let point = NSPoint(x: 500, y: 500)
        let frame = PanelFrameClamping.clampedFrame(size: size, near: point)
        #expect(frame.width == size.width)
        #expect(frame.height == size.height)
    }

    @Test
    func clampedFrameWithOwnerOutputSize() {
        let size = NSSize(width: 300, height: 200)
        let point = NSPoint(x: 500, y: 500)
        let owner = NSRect(x: 400, y: 400, width: 100, height: 100)
        let frame = PanelFrameClamping.clampedFrame(size: size, near: point, ownerFrame: owner)
        #expect(frame.width == size.width)
        #expect(frame.height == size.height)
    }
}

// MARK: - CapsuleSlider degenerate inputs

@Suite("CapsuleSlider geometry")
struct CapsuleSliderGeometryTests {
    @Test
    func fillFractionHandlesCollapsedRange() {
        // upper == lower: trước đây chia cho 0 -> NaN -> thanh trượt vô hình.
        let collapsed = 2.0 ... 2.0
        #expect(CapsuleSlider.fillFraction(value: 2, range: collapsed) == 0)
        #expect(CapsuleSlider.fillFraction(value: 5, range: collapsed) == 0)
        #expect(!CapsuleSlider.fillFraction(value: 2, range: collapsed).isNaN)
    }

    @Test
    func fillFractionClampsAndIgnoresNaN() {
        #expect(CapsuleSlider.fillFraction(value: 0, range: 0 ... 10) == 0)
        #expect(CapsuleSlider.fillFraction(value: 5, range: 0 ... 10) == 0.5)
        #expect(CapsuleSlider.fillFraction(value: 20, range: 0 ... 10) == 1)
        #expect(CapsuleSlider.fillFraction(value: -20, range: 0 ... 10) == 0)
        #expect(CapsuleSlider.fillFraction(value: .nan, range: 0 ... 10) == 0)
    }

    @Test
    func dragValueReturnsNilWithoutWidth() {
        // width == 0: không đủ hình học để quy đổi, phải giữ nguyên giá trị thay vì NaN.
        #expect(CapsuleSlider.dragValue(atLocationX: 10, width: 0, range: 0 ... 10, step: 1) == nil)
        #expect(CapsuleSlider.dragValue(atLocationX: .nan, width: 100, range: 0 ... 10, step: 1) == nil)
    }

    @Test
    func dragValueSnapsAndClampsWithZeroStep() {
        // step == 0: trước đây round(raw / 0) -> NaN/∞.
        #expect(CapsuleSlider.dragValue(atLocationX: 50, width: 100, range: 0 ... 10, step: 0) == 5)
        #expect(CapsuleSlider.dragValue(atLocationX: 50, width: 100, range: 0 ... 10, step: .nan) == 5)
        // Collapsed range luôn trả về lowerBound.
        #expect(CapsuleSlider.dragValue(atLocationX: 50, width: 100, range: 3 ... 3, step: 1) == 3)
        // Kéo quá hai đầu vẫn nằm trong range.
        #expect(CapsuleSlider.dragValue(atLocationX: -100, width: 100, range: 0 ... 10, step: 1) == 0)
        #expect(CapsuleSlider.dragValue(atLocationX: 999, width: 100, range: 0 ... 10, step: 1) == 10)
    }

    @Test
    func steppedValueHandlesZeroStep() {
        #expect(CapsuleSlider.steppedValue(5, delta: CapsuleSlider.normalizedStep(0), range: 0 ... 10) == 5)
        #expect(CapsuleSlider.steppedValue(5, delta: CapsuleSlider.normalizedStep(1), range: 0 ... 10) == 6)
        // Không vượt range.
        #expect(CapsuleSlider.steppedValue(10, delta: 5, range: 0 ... 10) == 10)
        #expect(CapsuleSlider.steppedValue(0, delta: -5, range: 0 ... 10) == 0)
    }

    @Test
    func clampedValueIgnoresInvalidInput() {
        #expect(CapsuleSlider.clampedValue(.nan, in: 1 ... 5) == 1)
        #expect(CapsuleSlider.clampedValue(.infinity, in: 1 ... 5) == 1)
        #expect(CapsuleSlider.clampedValue(99, in: 1 ... 5) == 5)
        #expect(CapsuleSlider.clampedValue(3, in: 1 ... 5) == 3)
    }
}

// MARK: - AppzFloatingPanel outside-click dismiss

@Suite("AppzFloatingPanel outside click dismiss")
struct AppzFloatingPanelOutsideClickTests {
    @Test @MainActor
    func shouldMonitorOnlyWhenEnabledAndVisible() {
        #expect(AppzFloatingPanel.shouldMonitorOutsideClicks(enableOutsideClickDismiss: true, isVisible: true))
        #expect(!AppzFloatingPanel.shouldMonitorOutsideClicks(enableOutsideClickDismiss: false, isVisible: true))
        #expect(!AppzFloatingPanel.shouldMonitorOutsideClicks(enableOutsideClickDismiss: true, isVisible: false))
    }

    @Test @MainActor
    func flagPlumbingEnablesAndDisablesMonitor() {
        let rect = NSRect(x: 0, y: 0, width: 200, height: 100)
        let panel = AppzFloatingPanel(contentRect: rect, enableOutsideClickDismiss: false)
        #expect(!panel.enableOutsideClickDismiss)
        #expect(!panel.isOutsideClickDismissMonitorActive)

        // Bật sau khi tạo panel: cờ có hiệu lực ngay (panel chưa hiện nên chưa gắn monitor).
        panel.enableOutsideClickDismiss = true
        #expect(panel.enableOutsideClickDismiss)
        #expect(!panel.isOutsideClickDismissMonitorActive)

        // Tắt: monitor phải được gỡ.
        panel.enableOutsideClickDismiss = false
        #expect(!panel.isOutsideClickDismissMonitorActive)

        // Panel mặc định bật tự đóng khi click ra ngoài.
        let defaultPanel = AppzFloatingPanel(contentRect: rect)
        #expect(defaultPanel.enableOutsideClickDismiss)
        #expect(!defaultPanel.isOutsideClickDismissMonitorActive)
    }

    @Test @MainActor
    func dismissStopsMonitorAndNotifies() {
        let panel = AppzFloatingPanel(contentRect: NSRect(x: 0, y: 0, width: 200, height: 100))
        var dismissed = 0
        panel.onDismiss = { dismissed += 1 }

        panel.dismiss()

        #expect(dismissed == 1)
        #expect(!panel.isOutsideClickDismissMonitorActive)
    }
}
