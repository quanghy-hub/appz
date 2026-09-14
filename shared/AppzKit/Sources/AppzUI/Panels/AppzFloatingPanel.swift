import AppKit
import SwiftUI

/// NSPanel chuẩn cho các ứng dụng macOS Menu Bar Utility (LSUIElement = true).
/// Hỗ trợ không cướp focus app đang dùng (.nonactivatingPanel), tự động lắng nghe click ra ngoài để đóng,
/// và tự căn lề chống tràn mép màn hình.
@MainActor
open class AppzFloatingPanel: NSPanel {
    private let outsideClickMonitor = PanelOutsideClickDismissalMonitor()
    public var onDismiss: (() -> Void)?

    public init(
        contentRect: NSRect = NSRect(
            x: 0,
            y: 0,
            width: AppzPanelMetrics.standardPopupWidth,
            height: AppzPanelMetrics.standardPopupHeight
        ),
        enableOutsideClickDismiss: Bool = true
    ) {
        super.init(
            contentRect: contentRect,
            styleMask: [.nonactivatingPanel, .borderless, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )

        isFloatingPanel = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        isMovableByWindowBackground = false
        hasShadow = true
        backgroundColor = .clear
        isOpaque = false
    }

    /// Định vị và hiển thị panel ngay dưới nút thanh Menu (Status Item) hoặc toạ độ neo
    open func showNear(anchorPoint: NSPoint, size: CGSize) {
        let clampedRect = PanelFrameClamping.clampedFrame(
            size: size,
            near: anchorPoint
        )
        setFrame(clampedRect, display: true)
        makeKeyAndOrderFront(nil)
        outsideClickMonitor.start(for: self) { [weak self] in
            self?.dismiss()
        }
    }

    /// Đóng panel
    open func dismiss() {
        outsideClickMonitor.stop()
        orderOut(nil)
        onDismiss?()
    }
}
