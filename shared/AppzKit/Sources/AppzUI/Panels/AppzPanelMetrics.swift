import CoreGraphics
import Foundation

/// Kích thước chuẩn dùng chung cho toàn bộ các ứng dụng trong hệ sinh thái (Monitor-Z, TapMouse, Translat-Z).
/// Đảm bảo tất cả popup window, floating panel, settings và permissions có kích thước và tỷ lệ đồng nhất.
public enum AppzPanelMetrics {
    // MARK: - Menu Bar Utility Popup (LSUIElement = true)

    /// Chiều rộng chuẩn chung cho popup khi click icon trên Menu Bar và các panel nhỏ (dịch nhanh, Clipz).
    /// 420pt đủ cho hàng Volume Mixer của Monitor-Z (tên app + thanh trượt) và hàng nút cuối popup.
    public static let standardPopupWidth: CGFloat = 420
    /// Chiều cao chuẩn của popup Menu Bar
    public static let standardPopupHeight: CGFloat = 480
    /// Kích thước chuẩn của popup Menu Bar
    public static let standardPopupSize = CGSize(width: standardPopupWidth, height: standardPopupHeight)

    /// Bề rộng tối thiểu cho NSMenu mở từ status item: đủ cho item dài nhất cộng cột
    /// phím tắt mà không trông trống. Popup nhiều nội dung (Monitor-Z) dùng
    /// ``standardPopupWidth``; menu ngắn dùng hằng này để đồng đều giữa các app.
    public static let statusMenuMinimumWidth: CGFloat = 300

    // MARK: - Floating Utility Panel (Quick Translate, Action Palette, Clipz)

    /// Chiều rộng floating panel gọn (HUD, Quick Translate)
    public static let compactPanelWidth: CGFloat = standardPopupWidth
    public static let compactPanelHeight: CGFloat = 240
    public static let compactPanelSize = CGSize(width: compactPanelWidth, height: compactPanelHeight)

    /// Chiều rộng panel tiện ích mở rộng (Clipboard History, Action Picker)
    public static let utilityPanelWidth: CGFloat = standardPopupWidth
    public static let utilityPanelHeight: CGFloat = 480
    public static let utilityPanelSize = CGSize(width: utilityPanelWidth, height: utilityPanelHeight)

    // MARK: - Dialogs & Preferences Windows

    /// Chiều rộng chuẩn của cửa sổ Cài đặt chính (Settings Window)
    public static let standardSettingsWidth: CGFloat = 860
    public static let standardSettingsHeight: CGFloat = 660
    public static let standardSettingsMinWidth: CGFloat = 820
    public static let standardSettingsMinHeight: CGFloat = 620

    /// Chiều rộng chuẩn của cửa sổ Cấp quyền (Permission Setup Window)
    public static let permissionWindowWidth: CGFloat = 520
    public static let permissionWindowHeight: CGFloat = 440

    /// Chiều rộng chuẩn của cửa sổ Ghi nhận phím tắt (Shortcut Recorder Panel)
    public static let shortcutRecorderWidth: CGFloat = 360
    public static let shortcutRecorderHeight: CGFloat = 160

    // MARK: - Dictation HUD Overlay

    /// Chiều rộng mong muốn của HUD dictation: rộng hơn popup menu bar để đủ 4 dòng chữ.
    public static let overlayWidth: CGFloat = 560
    /// Chiều cao tối thiểu của HUD: một dòng tiêu đề + một dòng nội dung.
    public static let overlayMinimumHeight: CGFloat = 96
    /// Khoảng hở dưới đáy màn hình: HUD nằm trên Dock, không che dòng đang gõ.
    public static let overlayBottomInset: CGFloat = 80
    /// Khoảng hở trên đỉnh màn hình: chừa menu bar.
    public static let overlayTopInset: CGFloat = 24

    // MARK: - UI Controls

    /// Chiều rộng cố định cho ô điều khiển hành động / phím tắt trong các dòng cài đặt
    public static let actionSlotWidth: CGFloat = 270
    /// Chiều cao cố định cho ô điều khiển hành động / phím tắt
    public static let actionSlotHeight: CGFloat = 28
}
