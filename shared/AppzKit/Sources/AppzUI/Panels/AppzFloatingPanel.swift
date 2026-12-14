import AppKit
import SwiftUI

/// NSPanel chuẩn cho các ứng dụng macOS Menu Bar Utility (LSUIElement = true).
/// Hỗ trợ không cướp focus app đang dùng (.nonactivatingPanel), tự động lắng nghe click ra ngoài để đóng,
/// và tự căn lề chống tràn mép màn hình.
@MainActor
open class AppzFloatingPanel: NSPanel {
    private let outsideClickMonitor = PanelOutsideClickDismissalMonitor()
    public var onDismiss: (() -> Void)?

    /// Tự đóng panel khi người dùng click ra ngoài. Đổi giá trị sau khi tạo panel cũng có hiệu lực ngay:
    /// bật thì gắn monitor (nếu panel đang hiện), tắt thì gỡ monitor.
    public var enableOutsideClickDismiss: Bool {
        didSet {
            guard oldValue != enableOutsideClickDismiss else { return }
            if enableOutsideClickDismiss {
                startOutsideClickMonitorIfNeeded()
            } else {
                stopOutsideClickMonitor()
            }
        }
    }

    /// `true` khi monitor click-ra-ngoài đang được gắn.
    public private(set) var isOutsideClickDismissMonitorActive = false

    public init(
        contentRect: NSRect = NSRect(
            x: 0,
            y: 0,
            width: AppzPanelMetrics.standardPopupWidth,
            height: AppzPanelMetrics.standardPopupHeight
        ),
        enableOutsideClickDismiss: Bool = true
    ) {
        self.enableOutsideClickDismiss = enableOutsideClickDismiss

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

    isolated deinit {
        outsideClickMonitor.stop()
    }

    // MARK: - Hiển thị / ẩn

    override open func orderFront(_ sender: Any?) {
        super.orderFront(sender)
        startOutsideClickMonitorIfNeeded()
    }

    override open func orderFrontRegardless() {
        super.orderFrontRegardless()
        startOutsideClickMonitorIfNeeded()
    }

    override open func makeKeyAndOrderFront(_ sender: Any?) {
        super.makeKeyAndOrderFront(sender)
        startOutsideClickMonitorIfNeeded()
    }

    override open func orderOut(_ sender: Any?) {
        stopOutsideClickMonitor()
        super.orderOut(sender)
    }

    override open func close() {
        stopOutsideClickMonitor()
        super.close()
    }

    /// Đóng panel
    open func dismiss() {
        stopOutsideClickMonitor()
        orderOut(nil)
        onDismiss?()
    }

    // MARK: - Outside click

    /// Quyết định (thuần, test được) có nên gắn monitor click-ra-ngoài hay không.
    static func shouldMonitorOutsideClicks(enableOutsideClickDismiss: Bool, isVisible: Bool) -> Bool {
        enableOutsideClickDismiss && isVisible
    }

    private func startOutsideClickMonitorIfNeeded() {
        guard !isOutsideClickDismissMonitorActive else { return }
        guard Self.shouldMonitorOutsideClicks(enableOutsideClickDismiss: enableOutsideClickDismiss, isVisible: isVisible) else {
            return
        }
        outsideClickMonitor.start(for: self) { [weak self] in
            self?.enableOutsideClickDismiss ?? false
        } dismiss: { [weak self] in
            self?.dismiss()
        }
        isOutsideClickDismissMonitorActive = true
    }

    private func stopOutsideClickMonitor() {
        outsideClickMonitor.stop()
        isOutsideClickDismissMonitorActive = false
    }
}
