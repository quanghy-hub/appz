import Foundation

/// Quy tắc "một cú bấm = một kết quả" (I1) + quyết định UP trong HOLD (I5)
/// của `STATE_MACHINE.md`. Mọi quyết định chặn/mở gesture của EventTapController
/// phải đi qua đây — unit test được, không còn if rải rác ở layer App.
public enum PressGestureExclusion {
    /// Kiểu gesture muốn chiếm cú bấm hiện tại.
    public enum Incoming {
        case drag
        case combo
        case longHold
    }

    /// I1: trả về `true` nếu `incoming` phải bị CHẶN vì cú bấm đã bị
    /// một loại gesture khác chiếm. Claim của chính `incoming` không tự chặn nó.
    ///
    /// - `dragForwarded`: drag đã chiếm (native down đã post, app/menu giữ nút)
    /// - `comboConsumed`: combo đã chiếm (`state == .consumedByCombo`)
    /// - `longHoldFired`: Long Hold đã chiếm
    public static func blocks(
        incoming: Incoming,
        dragForwarded: Bool,
        comboConsumed: Bool,
        longHoldFired: Bool
    ) -> Bool {
        switch incoming {
        case .drag:
            return comboConsumed || longHoldFired
        case .combo:
            return dragForwarded || longHoldFired
        case .longHold:
            return dragForwarded || comboConsumed
        }
    }

    /// I5: UP khi đang HOLD quyết định xử lý gì — Long Hold đã chạy thì đóng
    /// session không replay; chưa chạy thì coi như một click bình thường
    /// (không mất click khi giữ hơi lâu).
    public enum HoldUpResolution {
        case closeWithoutReplay
        case normalClick
    }

    public static func resolutionAfterHoldUp(longHoldFired: Bool) -> HoldUpResolution {
        longHoldFired ? .closeWithoutReplay : .normalClick
    }
}
