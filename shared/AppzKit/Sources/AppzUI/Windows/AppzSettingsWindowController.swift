import AppKit
import SwiftUI

/// Cửa sổ Settings dùng chung: tạo một lần, tái dùng, căn giữa khi cần và tuỳ chọn giãn theo nội dung.
///
/// Mỗi app tự cung cấp nội dung SwiftUI và kích thước; phần lifecycle (tái dùng window,
/// đưa cửa sổ về màn hình khả dụng, activate app) nằm ở đây.
@MainActor
open class AppzSettingsWindowController: NSWindowController, NSWindowDelegate {
    public enum Sizing: Equatable {
        /// Kích thước cố định.
        case fixed(NSSize)
        /// Theo `fittingSize` của nội dung mỗi lần mở (và khi gọi `fitToContent`).
        case fittingContent
    }

    /// Gọi khi cửa sổ đóng; app dùng để flush cấu hình hoặc dừng theo dõi.
    public var onClose: (() -> Void)?

    private let sizing: Sizing

    /// - Parameters:
    ///   - minSize: kích thước tối thiểu của **frame** (đã gồm titlebar) khi cho phép resize.
    public init(
        title: String,
        sizing: Sizing,
        styleMask: NSWindow.StyleMask = [.titled, .closable, .miniaturizable],
        minSize: NSSize? = nil,
        @ViewBuilder content: () -> some View
    ) {
        self.sizing = sizing
        let hostingView = NSHostingView(rootView: content())
        let size: NSSize = switch sizing {
        case let .fixed(size): size
        case .fittingContent: hostingView.fittingSize
        }
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: styleMask,
            backing: .buffered,
            defer: false
        )
        window.title = title
        window.isReleasedWhenClosed = false
        window.contentView = hostingView
        if let minSize {
            window.minSize = minSize
        }
        window.center()
        super.init(window: window)
        window.delegate = self
    }

    @available(*, unavailable)
    public required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// Hiện cửa sổ, giãn theo nội dung nếu cần và đưa về màn hình nếu đang nằm ngoài.
    public func show() {
        guard let window else { return }
        if sizing == .fittingContent {
            fitToContent(animate: false)
        }
        if !Self.isWindowReachable(frame: window.frame, visibleFrames: NSScreen.screens.map(\.visibleFrame)) {
            window.center()
        }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    /// Giãn cửa sổ theo `fittingSize` của nội dung, giữ mép trên cố định.
    public func fitToContent(animate: Bool = true) {
        guard let window, let hostingView = window.contentView else { return }
        let fitting = hostingView.fittingSize
        guard fitting.height > 0, fitting.width > 0 else { return }
        let currentContent = window.contentRect(forFrameRect: window.frame).size
        let deltaWidth = fitting.width - currentContent.width
        let deltaHeight = fitting.height - currentContent.height
        guard abs(deltaWidth) > 0.5 || abs(deltaHeight) > 0.5 else { return }
        var frame = window.frame
        // Giữ mép trên (origin.y giảm theo deltaHeight) và mép trái; áp cả deltaWidth lẫn deltaHeight.
        frame.origin.y -= deltaHeight
        frame.size.width += deltaWidth
        frame.size.height += deltaHeight
        window.setFrame(frame, display: true, animate: animate)
    }

    public func windowWillClose(_: Notification) {
        onClose?()
    }

    // MARK: - Reachability

    /// `true` khi `frame` chồng lên ít nhất một màn hình ít nhất `minimumArea` điểm².
    /// Cửa sổ bị kéo ra ngoài mọi màn hình (hoặc màn hình bị ngắt) trả `false`.
    public nonisolated static func isWindowReachable(
        frame: CGRect,
        visibleFrames: [CGRect],
        minimumArea: CGFloat = 100
    ) -> Bool {
        for visible in visibleFrames {
            let intersection = frame.intersection(visible)
            guard !intersection.isNull else { continue }
            if intersection.width * intersection.height >= minimumArea {
                return true
            }
        }
        return false
    }
}
