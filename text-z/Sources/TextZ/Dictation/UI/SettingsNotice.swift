import SwiftUI

/// Thông báo ngắn của **một** card Cài đặt.
///
/// Mỗi card giữ thông báo riêng: trước đây một biến `savedNotice` dùng chung bị vẽ trong card API key
/// nên lưu thuật ngữ hay lưu phím tắt lại báo lỗi ở sai chỗ. `id` mới cho mỗi thông báo để
/// ``SettingsNoticeArea`` khởi động lại đồng hồ tự tắt khi có thông báo mới.
struct SettingsNotice: Identifiable, Equatable {
    enum Style {
        case success
        case failure
    }

    let id: UUID
    let message: String
    let style: Style

    init(_ message: String, style: Style = .success) {
        id = UUID()
        self.message = message
        self.style = style
    }

    var isFailure: Bool {
        style == .failure
    }

    /// Lỗi cần thời gian đọc lâu hơn thông báo thành công.
    var dismissDelay: Duration {
        isFailure ? .seconds(6) : .seconds(3)
    }

    /// Lỗi có thêm icon cảnh báo để không chỉ dựa vào màu.
    var symbol: String {
        isFailure ? "exclamationmark.triangle.fill" : "checkmark.circle.fill"
    }

    var tint: Color {
        isFailure ? .red : .green
    }

    var accessibilityText: String {
        isFailure ? L10n.format("dictation.notice.errorPrefixFormat", message) : message
    }
}

/// Vùng thông báo của một card: tự tắt sau vài giây, lỗi thì đỏ kèm icon cảnh báo.
///
/// Đặt `SettingsNoticeArea(notice: $someNotice)` trong card tương ứng; không có thông báo thì không chiếm chỗ.
struct SettingsNoticeArea: View {
    @Binding var notice: SettingsNotice?

    var body: some View {
        if let notice {
            Label(notice.message, systemImage: notice.symbol)
                .font(.caption)
                .foregroundStyle(notice.tint)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .combine)
                .accessibilityLabel(notice.accessibilityText)
                .task(id: notice.id) {
                    try? await Task.sleep(for: notice.dismissDelay)
                    guard !Task.isCancelled else { return }
                    self.notice = nil
                }
        }
    }
}
