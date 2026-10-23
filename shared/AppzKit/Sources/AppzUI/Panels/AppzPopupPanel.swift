import AppKit

/// NSPanel cho popup tương tác của app menu bar (ví dụ popup dịch, Clipz): không viền, không cướp focus app đang dùng
/// (.nonactivatingPanel), nổi trên cùng, nhận bàn phím, không tự ẩn khi app mất focus.
/// Khác `AppzFloatingPanel` (kiểu launcher): không tự hiện ở mọi Space, tuỳ chọn kéo giãn / kéo di chuyển,
/// việc đóng khi click ra ngoài do panel con tự gắn `PanelOutsideClickDismissalMonitor`.
@MainActor
open class AppzPopupPanel: NSPanel {
    public init(contentRect: NSRect, resizable: Bool = false, movableByWindowBackground: Bool = false) {
        var styleMask: NSWindow.StyleMask = [.borderless, .nonactivatingPanel]
        if resizable {
            styleMask.insert(.resizable)
        }
        super.init(contentRect: contentRect, styleMask: styleMask, backing: .buffered, defer: false)

        level = .floating
        isMovableByWindowBackground = movableByWindowBackground
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
    }

    /// Cho panel nhận focus bàn phím khi người dùng bấm vào ô nhập bên trong.
    override open var canBecomeKey: Bool {
        true
    }
}
