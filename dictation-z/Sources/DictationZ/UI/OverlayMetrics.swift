import CoreGraphics

/// Số đo của panel overlay dictation — một nguồn duy nhất cho ``OverlayController`` và ``OverlayView``.
///
/// Trước đây các số này nằm rải rác (controller giữ 560/96/80/24, view tự khai lại 560) nên đổi một chỗ
/// là panel lệch khỏi nội dung. `AppzPanelMetrics` trong AppzKit là nhà chung của các số đo panel;
/// khi bộ số đo HUD được thêm vào đó thì chuyển các hằng số này sang, còn hiện tại chúng được khai báo
/// một lần ở đây (không lặp lại trong view) và luôn bị kẹp theo `visibleFrame` khi đặt panel.
enum OverlayMetrics {
    /// Chiều rộng mong muốn của panel: rộng hơn popup menu bar để đủ 4 dòng chữ.
    /// Khi `AppzPanelMetrics` có bộ số đo HUD thì chuyển hằng số này sang đó.
    static let width: CGFloat = 560

    /// Chiều cao tối thiểu: một dòng tiêu đề + một dòng nội dung.
    static let minimumHeight: CGFloat = 96

    /// Khoảng hở dưới đáy màn hình: nằm trên Dock, không che dòng đang gõ.
    static let bottomInset: CGFloat = 80

    /// Khoảng hở trên đỉnh màn hình: chừa menu bar.
    static let topInset: CGFloat = 24
}
