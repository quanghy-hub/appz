import AppzUI
import CoreGraphics

/// Số đo riêng của Dictation-Z không có sẵn trong token dùng chung
/// (`AppzPanelMetrics`/`AppzSettingsMetrics`). Đặt tên một chỗ thay vì rải
/// literal trong view; giá trị giữ nguyên như trước khi gom.
enum DictationMetrics {
    /// Bo góc HUD overlay (trước đây là literal 14 ở hai chỗ trong OverlayView).
    static let overlayCornerRadius: CGFloat = 14
    /// Chấm trạng thái đầu HUD overlay.
    static let overlayDotSize: CGFloat = 9
    /// Chấm trạng thái đầu HUD overlay, thụt từ dòng tiêu đề xuống.
    static let overlayDotTopPadding: CGFloat = 6

    /// Chấm trạng thái có/thiếu API key trong card Thứ tự engine.
    static let statusDotSize: CGFloat = 6
    /// Nút mũi tên đổi thứ tự engine: giữ nguyên hit target 22pt như trước.
    static let engineMoveButtonSize: CGFloat = 22

    /// Ô nhập thuật ngữ trong Settings.
    static let vocabularyEditorHeight: CGFloat = 110
    /// Viền ô nhập thuật ngữ: nhỏ hơn bo góc card dùng chung 2pt.
    static let vocabularyBorderCornerRadius: CGFloat = AppzSettingsMetrics.cardCornerRadius - 2
}
