import AppKit
import AppzUI
import SwiftUI

/// Window Controller hiển thị modal gán phím chuyên dụng với quyền ưu tiên cao nhất.
/// Phong cách đồng bộ, chặn toàn bộ các kích hoạt khác khi gán.
///
/// Lifecycle: controller là `NSWindowDelegate` của cửa sổ của chính nó, nên mọi đường đóng cửa sổ
/// (nút X, `close()`, `performClose:`) đều dừng EventTap trong `windowWillClose`. Nếu không, tap ưu tiên
/// cao sẽ tiếp tục nuốt toàn bộ bàn phím hệ thống và `guard !isRecording` chặn việc mở lại.
@MainActor
public final class AppzShortcutRecorderWindowController: NSWindowController, NSWindowDelegate {
    public static let shared = AppzShortcutRecorderWindowController()

    /// Callback của phiên gán phím hiện tại (internal để test khẳng định đóng bằng nút X không phát shortcut).
    var completion: ((AppzShortcut?) -> Void)?
    /// Recorder của phiên gán phím hiện tại (internal để test).
    let recorder = AppzShortcutRecorder()

    public init() {
        let contentSize = CGSize(
            width: AppzPanelMetrics.shortcutRecorderWidth,
            height: AppzPanelMetrics.shortcutRecorderHeight
        )
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: contentSize),
            styleMask: [.titled, .closable, .hudWindow],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.center()
        window.title = "Gán phím tắt (Shortcut Recording)"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.level = .floating

        super.init(window: window)

        // Bắt buộc: không có delegate thì nút X đóng cửa sổ mà EventTap vẫn nuốt bàn phím.
        window.delegate = self

        let contentView = NSHostingView(
            rootView: ShortcutRecorderModalView(
                recorder: recorder,
                onCancel: { [weak self] in self?.closeAndComplete(nil) },
                onComplete: { [weak self] shortcut in self?.closeAndComplete(shortcut) }
            )
        )
        // Khớp tuyệt đối với content size của cửa sổ (`AppzPanelMetrics`) để SwiftUI không bị cắt.
        contentView.frame = NSRect(origin: .zero, size: contentSize)
        contentView.autoresizingMask = [.width, .height]
        window.contentView = contentView
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        // Cửa sổ/controller được giải phóng trên main thread; phải nhả EventTap để không còn nuốt phím.
        let recorder = self.recorder
        MainActor.assumeIsolated {
            recorder.stopRecording(notify: false)
        }
    }

    /// Hiển thị cửa sổ gán phím ưu tiên cao
    public static func show(completion: @escaping (AppzShortcut?) -> Void) {
        shared.completion = completion
        shared.window?.center()
        shared.showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
        shared.window?.makeKeyAndOrderFront(nil)
        shared.recorder.startRecording { [weak shared] shortcut in
            shared?.closeAndComplete(shortcut)
        }
    }

    /// Dừng ghi phím. Idempotent và không phát shortcut nào cho callback.
    func stopRecording() {
        recorder.stopRecording(notify: false)
    }

    /// Cửa sổ bị đóng (nút X, Cmd-W, `close()`): dừng tap và hủy callback.
    /// Không gọi `completion(nil)` vì nil ở đây sẽ bị hiểu là "xóa phím tắt đã lưu".
    public func windowWillClose(_: Notification) {
        stopRecording()
        completion = nil
    }

    private func closeAndComplete(_ shortcut: AppzShortcut?) {
        recorder.stopRecording(notify: false)
        window?.orderOut(nil)
        let callback = completion
        completion = nil
        callback?(shortcut)
    }
}

private struct ShortcutRecorderModalView: View {
    @ObservedObject var recorder: AppzShortcutRecorder
    let onCancel: () -> Void
    let onComplete: (AppzShortcut?) -> Void

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "keyboard.badge.ellipsis")
                .font(.system(size: 28))
                .foregroundColor(.accentColor)

            Text("Đang chờ phím tắt...")
                .font(.system(size: 15, weight: .bold))

            if !recorder.activeModifiers.isEmpty {
                Text(recorder.activeModifiers.map(\.symbol).joined(separator: " "))
                    .font(.system(size: 18, weight: .bold, design: .monospaced))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 3)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Color.secondary.opacity(0.15)))
            } else {
                Text("Bấm tổ hợp phím bất kỳ hoặc Esc để hủy")
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
            }

            HStack {
                Button("Hủy (Esc)") {
                    onCancel()
                }
                .keyboardShortcut(.cancelAction)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(
            width: AppzPanelMetrics.shortcutRecorderWidth,
            height: AppzPanelMetrics.shortcutRecorderHeight
        )
    }
}
