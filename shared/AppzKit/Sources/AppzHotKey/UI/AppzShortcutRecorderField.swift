import SwiftUI

/// SwiftUI Field cho phép gán phím tắt tiện lợi trực tiếp trong màn hình Cài đặt (Settings).
/// Khi nhấn vào, tự động kích hoạt EventTap ưu tiên cao nhất, chặn hoàn toàn các phím hệ thống khác.
public struct AppzShortcutRecorderField: View {
    @Binding public var shortcut: AppzShortcut?
    @StateObject private var recorder = AppzShortcutRecorder()
    private let placeholder: String

    public init(shortcut: Binding<AppzShortcut?>, placeholder: String = "Nhấn để gán phím...") {
        _shortcut = shortcut
        self.placeholder = placeholder
    }

    public var body: some View {
        Button {
            if recorder.isRecording {
                recorder.stopRecording(notify: false)
            } else {
                // Esc trong recorder thông báo lại snapshot trước khi ghi: đồng bộ recorder với
                // binding hiện tại để Esc giữ nguyên phím tắt đã lưu (chỉ Delete mới xoá bằng nil).
                recorder.synchronizeCurrentShortcut(shortcut)
                recorder.startRecording { newShortcut in
                    // Binding là `AppzShortcut?`: forward cả nil để Delete-to-clear thực sự xóa phím tắt.
                    shortcut = newShortcut
                }
            }
        } label: {
            HStack(spacing: 6) {
                if recorder.isRecording {
                    Circle()
                        .fill(Color.red)
                        .frame(width: 8, height: 8)
                    Text(recorder.activeModifiers.isEmpty ? "Đang chờ phím..." : recorder.activeModifiers.map(\.symbol).joined())
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                        .foregroundColor(.accentColor)
                } else if let shortcut {
                    Text(shortcut.displayString)
                        .font(.system(size: 12, weight: .medium, design: .monospaced))
                } else {
                    Text(placeholder)
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color(nsColor: .controlBackgroundColor))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .stroke(
                                recorder.isRecording ? Color.accentColor : Color(nsColor: .separatorColor),
                                lineWidth: recorder.isRecording ? 1.5 : 1
                            )
                    )
            )
        }
        .buttonStyle(.plain)
        .onDisappear {
            recorder.stopRecording(notify: false)
        }
    }
}
