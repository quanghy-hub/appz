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
        enableOutsideClickDismiss _: Bool = true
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

    /// Đóng panel
    open func dismiss() {
        outsideClickMonitor.stop()
        orderOut(nil)
        onDismiss?()
    }
}
