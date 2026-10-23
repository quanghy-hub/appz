import AppKit
import AppzUI
import SwiftUI

/// Window Controller hiển thị modal gán phím chuyên dụng với quyền ưu tiên cao nhất.
/// Phong cách đồng bộ, chặn toàn bộ các kích hoạt khác khi gán.
@MainActor
public final class AppzShortcutRecorderWindowController: NSWindowController {
    public static let shared = AppzShortcutRecorderWindowController()

    private var completion: ((AppzShortcut?) -> Void)?
    private let recorder = AppzShortcutRecorder()

    public init() {
        let window = NSWindow(
            contentRect: NSRect(
                x: 0,
                y: 0,
                width: AppzPanelMetrics.shortcutRecorderWidth,
                height: AppzPanelMetrics.shortcutRecorderHeight
            ),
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

        let contentView = NSHostingView(
            rootView: ShortcutRecorderModalView(
                recorder: recorder,
                onCancel: { [weak self] in self?.closeAndComplete(nil) },
                onComplete: { [weak self] shortcut in self?.closeAndComplete(shortcut) }
            )
        )
        window.contentView = contentView
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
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

    private func closeAndComplete(_ shortcut: AppzShortcut?) {
        recorder.stopRecording(notify: false)
        window?.orderOut(nil)
        let cb = completion
        completion = nil
        cb?(shortcut)
    }
}

private struct ShortcutRecorderModalView: View {
    @ObservedObject var recorder: AppzShortcutRecorder
    let onCancel: () -> Void
    let onComplete: (AppzShortcut?) -> Void

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "keyboard.badge.ellipsis")
                .font(.system(size: 32))
                .foregroundColor(.accentColor)

            Text("Đang chờ phím tắt...")
                .font(.system(size: 16, weight: .bold))

            if !recorder.activeModifiers.isEmpty {
                Text(recorder.activeModifiers.map(\.symbol).joined(separator: " "))
                    .font(.system(size: 20, weight: .bold, design: .monospaced))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 4)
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
            .padding(.top, 4)
        }
        .padding(20)
        .frame(width: 340, height: 170)
    }
}
