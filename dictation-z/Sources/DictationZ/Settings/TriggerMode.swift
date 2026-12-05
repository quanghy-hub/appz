import Foundation

/// Cách phím Fn kích hoạt dictation.
enum TriggerMode: String, CaseIterable, Identifiable {
    /// Nhấn rồi thả để bắt đầu, nhấn lần nữa để dừng.
    case toggle
    /// Giữ Fn trong lúc nói, thả để chèn.
    case hold

    var id: String {
        rawValue
    }

    var displayName: String {
        switch self {
        case .toggle:
            "Nhấn để bắt đầu/dừng"
        case .hold:
            "Giữ để nói"
        }
    }

    var detail: String {
        switch self {
        case .toggle:
            "Bấm Fn một lần để bắt đầu thu, bấm lần nữa để dừng và chèn."
        case .hold:
            "Giữ Fn trong lúc nói, thả ra để dừng và chèn."
        }
    }
}
