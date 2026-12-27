import AppzUI
import CoreGraphics

/// Số đo riêng của Dictation không có sẵn trong token dùng chung
/// (`AppzPanelMetrics`/`AppzSettingsMetrics`). Đặt tên một chỗ thay vì rải
/// literal trong view; giá trị giữ nguyên như trước khi gom.
enum DictationMetrics {
    /// Bo góc thẻ HUD mở rộng (squircle hiện đại kiểu macOS glass).
    static let overlayCornerRadius: CGFloat = 20
    /// Bề rộng capsule gọn khi đang nghe chưa có chữ (đủ chỗ cho chấm pulse, waveform, badge, timer và 3 nút).
    static let overlayCompactWidth: CGFloat = 348
    /// Bề rộng capsule gọn khi đang xử lý.
    static let overlayProcessingWidth: CGFloat = 210
    /// Chiều cao capsule gọn (cùng nhịp cho nghe rỗng và processing).
    static let overlayCompactHeight: CGFloat = 48
    /// Đệm ngang/dọc của HUD capsule và thẻ mở rộng.
    static let overlayCapsuleHorizontalPadding: CGFloat = 14
    static let overlayCardHorizontalPadding: CGFloat = 16
    static let overlayCardVerticalPadding: CGFloat = 13
    /// Chấm trạng thái đầu HUD overlay.
    static let overlayDotSize: CGFloat = 9
    /// Vòng sáng pulse quanh chấm trạng thái đang ghi âm.
    static let overlayDotHaloSize: CGFloat = 18
    /// Kích thước nút tròn điều khiển (đạt chuẩn hit target >= 24pt).
    static let overlayControlButtonSize: CGFloat = 26
    /// Số đo thanh sóng âm trực quan theo mức micro thật.
    static let overlayWaveformBarCount = 11
    static let overlayWaveformBarWidth: CGFloat = 2.5
    static let overlayWaveformSpacing: CGFloat = 2.5
    static let overlayWaveformMinHeight: CGFloat = 4
    static let overlayWaveformMaxHeight: CGFloat = 20

    /// Chấm trạng thái có/thiếu API key trong card Thứ tự engine.
    static let statusDotSize: CGFloat = 6
    /// Nút mũi tên đổi thứ tự engine: hit target tối thiểu 24pt (chuẩn `AGENTS.md`).
    static let engineMoveButtonSize: CGFloat = 24

    /// Ô nhập thuật ngữ trong Settings.
    static let vocabularyEditorHeight: CGFloat = 110
    /// Viền ô nhập thuật ngữ: nhỏ hơn bo góc card dùng chung 2pt.
    static let vocabularyBorderCornerRadius: CGFloat = AppzSettingsMetrics.cardCornerRadius - 2
}
