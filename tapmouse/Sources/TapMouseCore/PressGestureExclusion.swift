import Foundation

/// Quy tắc "một cú bấm = một kết quả" (I1) + quyết định UP trong HOLD (I5)
/// của `STATE_MACHINE.md`. Mọi quyết định chặn/mở gesture của EventTapController
/// phải đi qua đây — unit test được, không còn if rải rác ở layer App.
///
/// Từ bản này, các luật còn lại của bảng Invariants cũng có **cổng duy nhất ở Core**:
/// - I2 `NativeClickReplayPlan` (replay = DOWN ngay, UP hoãn, không bao giờ atomic)
/// - I3/I7 `activatesDrag(distance:)` + `dragRoute(distance:dragForwarded:)` (ngưỡng 10pt)
/// - I4 `resolutionAfterShortClick` / `resolutionAfterDoubleClick` (Double ON không action → SINGLE)
/// - I6 `dragRoute` nhánh `.nativeForwarded` (native down đã post → dragged/UP đi native)
/// - I9 `watchdogVerdict(dragForwarded:silence:heldDuration:timeout:)`
/// - I11 `tracksBounceMarker(hasSession:recognizerHandles:)` + `isBounceDown(...)`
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
            comboConsumed || longHoldFired
        case .combo:
            dragForwarded || longHoldFired
        case .longHold:
            dragForwarded || comboConsumed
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

    /// Cách kết thúc một cú bấm khi nhả nút.
    public enum PressEndResolution: Equatable, Sendable {
        /// Drag/combo/long-hold đã chiếm cú bấm → đóng, **không** click, **không** replay.
        case closeWithoutClick
        /// Chưa ai chiếm → resolve click bình thường (single/double/replay).
        case resolveClick
    }

    /// I1 + I5 + I7: nhả nút sau khi đã có gesture chiếm cú bấm thì không được resolve thành
    /// click/replay nữa (nếu không một cú bấm ra hai kết quả: menu + replay, combo + click…).
    public static func resolutionAtPressEnd(
        dragForwarded: Bool,
        comboConsumed: Bool,
        longHoldFired: Bool
    ) -> PressEndResolution {
        dragForwarded || comboConsumed || longHoldFired ? .closeWithoutClick : .resolveClick
    }

    // MARK: - I3 / I6 / I7: ngưỡng drag và quyền đi native

    /// Kết quả cho một event dragged của session đang giữ nút.
    public enum DragRoute: Equatable, Sendable {
        /// I6: native down đã post (`dragForwarded`) → event đi native, **không** kiểm lại ngưỡng
        /// và không bao giờ bị nuốt nữa (app/menu đang giữ nút).
        case nativeForwarded
        /// I3/I7: đã vượt `dragActivationDistance` → post native down, hủy replay/single của cú này.
        case activatedNativeDown
        /// I3/I7: dưới ngưỡng (rung tay / drift vài px) → nuốt, cú bấm resolve đúng **một** lần.
        case swallowed
    }

    /// I3/I7: chỉ di chuyển ≥ `dragActivationDistance` (10pt) mới là drag thật.
    /// Giá trị không hữu hạn/âm không bao giờ kích hoạt drag.
    public static func activatesDrag(
        distance: Double,
        activationDistance: Double = TapMouseConstants.dragActivationDistance
    ) -> Bool {
        guard distance.isFinite, distance > 0, activationDistance.isFinite, activationDistance > 0 else {
            return false
        }
        return distance >= activationDistance
    }

    /// I3 + I6 + I7 gộp thành một quyết định duy nhất cho nhánh dragged.
    public static func dragRoute(
        distance: Double,
        dragForwarded: Bool,
        activationDistance: Double = TapMouseConstants.dragActivationDistance
    ) -> DragRoute {
        if dragForwarded {
            return .nativeForwarded
        }
        return activatesDrag(distance: distance, activationDistance: activationDistance)
            ? .activatedNativeDown
            : .swallowed
    }

    // MARK: - I2: replay click = DOWN ngay, UP hoãn

    /// I2: kế hoạch post một cú click native. DOWN post ngay (`postDownDelay == 0`), UP hoãn
    /// `postUpDelay` (> 0). Post down+up trong cùng một batch làm AppKit xử lý cả hai trong cùng
    /// run-loop pass → NSMenu tracking thoát ngay khi vừa mở → menu "zombie".
    public struct NativeClickReplayPlan: Equatable, Sendable {
        /// Trần dưới của delay UP: cấu hình sai (0 hoặc âm) bị nâng lên mức này để replay
        /// không bao giờ trở thành atomic.
        public static let minimumUpSplitDelay: TimeInterval = 0.001

        public let postDownDelay: TimeInterval
        public let postUpDelay: TimeInterval
        public let timestampOffset: UInt64

        public init(
            upSplitDelay: TimeInterval = TapMouseConstants.nativeClickUpSplitDelay,
            timestampOffset: UInt64 = TapMouseConstants.nativeClickTimestampOffset
        ) {
            postDownDelay = 0
            postUpDelay = upSplitDelay.isFinite && upSplitDelay >= Self.minimumUpSplitDelay
                ? upSplitDelay
                : Self.minimumUpSplitDelay
            self.timestampOffset = timestampOffset > 0 ? timestampOffset : 1
        }

        /// Luôn `false`: cổng I2 không biểu diễn được trạng thái atomic.
        public var isAtomic: Bool {
            postDownDelay >= postUpDelay
        }
    }

    // MARK: - I4: Double ON không action → fallback SINGLE

    /// Kết quả của một cú click (nguồn: `ButtonClickActionRecognizer` + session FSM).
    public enum ClickResolution: Equatable, Sendable {
        /// Double được arm và đã đủ 2 click, có action Double → chạy Double.
        case runDoubleAction
        /// I4: Double ON nhưng không gán action (hoặc Double OFF) → fallback SINGLE.
        case runSingleAction
        /// Không có action nào → replay native click (I2 áp dụng cho cặp DOWN/UP này).
        case replayNativeClick
        /// Double ON → còn chờ click thứ hai trong `doubleClickWindow` (t2).
        case waitForSecondClick
    }

    /// I4: click đầu tiên khi đã biết có Double ON hay không.
    public static func resolutionAfterShortClick(doubleArmed: Bool, hasSingleAction: Bool) -> ClickResolution {
        guard doubleArmed else {
            return hasSingleAction ? .runSingleAction : .replayNativeClick
        }
        return .waitForSecondClick
    }

    /// I4: click thứ hai (DOUBLE) — Double ON mà không gán action thì **không** được nuốt cú bấm:
    /// fallback SINGLE, không có SINGLE thì replay native.
    public static func resolutionAfterDoubleClick(hasDoubleAction: Bool, hasSingleAction: Bool) -> ClickResolution {
        if hasDoubleAction {
            return .runDoubleAction
        }
        return hasSingleAction ? .runSingleAction : .replayNativeClick
    }

    // MARK: - I9: watchdog không nuốt drag active

    public enum WatchdogVerdict: Equatable, Sendable {
        /// Chưa tới ngưỡng → gia hạn watchdog.
        case keepWaiting
        /// I9: drag đang mở native (app/menu giữ nút) → ngưng di chuyển không phải UP, không đụng.
        case forwardDragContinuation
        /// Chưa từng post native down → dọn state, **không** phát UP mồ côi (I12).
        case clearWithoutNativeUp
        /// I9: buộc phải dọn một drag session → **bắt buộc** phát `postNativeUp` trước khi clear.
        case clearAndPostNativeUp
    }

    /// I9: khi `dragForwarded == true` watchdog theo dõi **thời gian im lặng** (`silence`) chứ không
    /// phải tổng thời gian từ lúc bấm (`heldDuration`); nếu buộc phải clear thì phải phát native UP.
    public static func watchdogVerdict(
        dragForwarded: Bool,
        silence: TimeInterval,
        heldDuration: TimeInterval,
        timeout: TimeInterval = TapMouseConstants.primaryHoldWatchdogTimeout
    ) -> WatchdogVerdict {
        guard timeout > 0, timeout.isFinite else { return .keepWaiting }
        if dragForwarded {
            return silence > timeout ? .clearAndPostNativeUp : .forwardDragContinuation
        }
        return heldDuration > timeout ? .clearWithoutNativeUp : .keepWaiting
    }

    // MARK: - I11: bounce filter chỉ áp dụng cho nút TapMouse đang quản lý

    /// I11: chỉ ghi mốc `lastPrimaryUp` khi TapMouse thực sự quản lý nút đó. Nút không quản lý
    /// (vd. left click không mapping) phải pass-through: ghi UP của drag rồi bounce-suppress DOWN
    /// kế tiếp sẽ nuốt UP tương ứng → NSDraggingSession không nhận mouseUp → drag dính (chỉ Esc hủy).
    public static func tracksBounceMarker(hasSession: Bool, recognizerHandles: Bool) -> Bool {
        hasSession || recognizerHandles
    }

    /// I4 + I11: DOWN có phải nhiễu contact không. `0` ở ngưỡng thời gian hoặc khoảng cách = tắt filter.
    public static func isBounceDown(
        sinceLastUp: TimeInterval,
        distance: Double,
        minimumDoubleClickInterval: TimeInterval,
        maximumBounceDistance: Double
    ) -> Bool {
        guard minimumDoubleClickInterval > 0, maximumBounceDistance > 0, sinceLastUp >= 0, sinceLastUp.isFinite,
              sinceLastUp < minimumDoubleClickInterval, distance.isFinite else { return false }
        return distance <= maximumBounceDistance
    }
}
