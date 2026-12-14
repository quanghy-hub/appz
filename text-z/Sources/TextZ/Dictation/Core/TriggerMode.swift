import Foundation

/// Cách phím tắt đã gán kích hoạt dictation.
///
/// `Fn` không còn là phím kích hoạt: user gán tổ hợp bất kỳ trong Settings, nên copy phải nói
/// "phím tắt" thay vì một phím cụ thể.
public enum TriggerMode: String, CaseIterable, Identifiable {
    /// Nhấn rồi thả để bắt đầu, nhấn lần nữa để dừng.
    case toggle
    /// Giữ phím tắt trong lúc nói, thả để chèn.
    case hold

    public var id: String {
        rawValue
    }

    public var displayName: String {
        switch self {
        case .toggle:
            L10n.string("dictation.trigger.toggle.displayName")
        case .hold:
            L10n.string("dictation.trigger.hold.displayName")
        }
    }

    public var detail: String {
        switch self {
        case .toggle:
            L10n.string("dictation.trigger.toggle.detail")
        case .hold:
            L10n.string("dictation.trigger.hold.detail")
        }
    }
}
