import CoreGraphics
import Foundation

/// I12 — DOWN và UP của cùng một cú bấm phải cùng số phận ở phía app.
///
/// Mỗi nhánh FSM (session, combo, recognizer, bounce, normalizer…) tự quyết UP theo trạng thái
/// lúc UP đến, nên khi trạng thái đổi giữa DOWN và UP thì hai nửa đi hai đường:
/// - DOWN tới app, UP bị nuốt → app tưởng nút vẫn giữ → **dính chuột** (vd. combo bị chặn cho
///   DOWN chạy native, rồi UP rơi vào recognizer và bị nuốt).
/// - DOWN bị nuốt, UP/dragged lọt xuống app → drag/UP mồ côi (vd. nhả nút primary trước nút phụ).
///
/// Một cú bấm hoặc tới app trọn vẹn (DOWN, các dragged, UP) hoặc bị giữ trọn vẹn.
/// Mọi event tap có thể nuốt sự kiện chuột phải đưa quyết định cuối qua `resolve` ở MỘT điểm ra,
/// để refactor nhánh bên trong không thể tạo lại cú bấm một nửa.
public struct PressLedger {
    public enum Phase: Equatable, Sendable {
        case down
        case dragged
        case up
    }

    /// Quyết định cuối thay cho quyết định của FSM.
    public enum Verdict: Equatable, Sendable {
        /// Giữ quyết định của FSM.
        case keep
        /// FSM định nuốt dragged/UP nhưng app đã nhận DOWN → phải cho qua.
        case forcePass
        /// FSM định cho qua UP/dragged nhưng app chưa từng nhận DOWN → phải nuốt.
        case forceSwallow
    }

    private enum Delivery {
        case delivered
        case withheld
    }

    /// Nút không có mục = không biết (vd. DOWN xảy ra lúc tap tắt) → không bao giờ ép, vì nuốt nhầm
    /// một UP mà app cần còn tệ hơn để lọt một UP thừa.
    private var deliveries: [MouseButton: Delivery] = [:]

    public init() {}

    /// Quyết định cuối cho một sự kiện thật (không do TapMouse post) mà FSM muốn cho qua (`fsmPasses`)
    /// hoặc nuốt.
    public mutating func resolve(_ phase: Phase, button: MouseButton, fsmPasses: Bool) -> Verdict {
        switch phase {
        case .down:
            if fsmPasses {
                deliveries[button] = .delivered
            } else if deliveries[button] != .delivered {
                // App còn giữ DOWN của cú trước (UP chưa tới) thì vẫn coi là đang giữ.
                deliveries[button] = .withheld
            }
            return .keep
        case .dragged:
            return Self.verdict(deliveries[button], fsmPasses: fsmPasses)
        case .up:
            return Self.verdict(deliveries.removeValue(forKey: button), fsmPasses: fsmPasses)
        }
    }

    private static func verdict(_ delivery: Delivery?, fsmPasses: Bool) -> Verdict {
        switch delivery {
        case .delivered where !fsmPasses:
            .forcePass
        case .withheld where fsmPasses:
            .forceSwallow
        default:
            .keep
        }
    }

    /// Sự kiện do chính TapMouse post (replay, drag native down/up, release khi reset) tới app.
    public mutating func recordSynthetic(_ phase: Phase, button: MouseButton) {
        switch phase {
        case .down:
            deliveries[button] = .delivered
        case .up:
            deliveries[button] = nil
        case .dragged:
            break
        }
    }

    /// Tap tắt / mất quyền / reset: không còn biết app đang giữ gì → quên hết, không ép gì nữa.
    public mutating func reset() {
        deliveries.removeAll()
    }

    public func appHoldsDown(_ button: MouseButton) -> Bool {
        deliveries[button] == .delivered
    }

    /// I10: các nút app **thực sự** đang giữ DOWN (đã nhận DOWN, chưa nhận UP).
    /// Khi `stop()`/`pause()`/`resetInputState()`/mất quyền, chỉ những nút này cần synthetic
    /// `mouseUp` — phát mù cho mọi nút sẽ đẻ ra UP mồ côi (I12).
    public var buttonsHoldingDown: [MouseButton] {
        MouseButton.allCases.filter { deliveries[$0] == .delivered }
    }

    /// Mọi nút còn **cú bấm mở** ở phía app: đã nhận DOWN (`delivered`) hoặc DOWN bị nuốt nhưng UP
    /// chưa tới (`withheld`). UP bị mất/thất lạc sẽ để lại entry ở đây → property test bắt được
    /// "lost release" (I12) trước khi nó thành chuột dính trên máy thật.
    public var openPresses: [MouseButton] {
        MouseButton.allCases.filter { deliveries[$0] != nil }
    }
}

// MARK: - I8 / I10: cổng post sự kiện nhả & xả nút khi dừng

public extension PressLedger {
    /// I8: `CGEventType` của sự kiện nhả cho từng nút. Mapping **duy nhất** nằm ở Core để mọi nhánh
    /// post UP (replay, drag native, release khi reset) không thể gửi nhầm kiểu `mouseDown` làm
    /// sự kiện nhả — post DOWN thay UP là nguồn gốc của "dính chuột" (app không bao giờ nhận nhả).
    static func releaseEventType(for button: MouseButton) -> CGEventType {
        switch button {
        case .left:
            .leftMouseUp
        case .right:
            .rightMouseUp
        case .middle, .button3, .button4:
            .otherMouseUp
        }
    }

    /// I8: đích **duy nhất** cho mọi sự kiện TapMouse tự post. Không bao giờ post thêm vào
    /// `.cghidEventTap`: macOS sẽ route bản post xuống session lần nữa → double click/drag trùng.
    static let syntheticPostTarget: CGEventTapLocation = .cgSessionEventTap
}

/// I10: kế hoạch xả nút khi `stop()` / `pause()` / `resetInputState()` (sleep/wake/switch space) /
/// mất quyền Accessibility.
///
/// Hai nửa của I10:
/// 1. chỉ phát synthetic `mouseUp` cho nút app **thực sự** đang giữ (`PressLedger.buttonsHoldingDown`),
///    không phát mù cho mọi nút khi chưa từng bị giữ;
/// 2. **flush đồng bộ** mọi replay UP đang hoãn (`pendingReplayUps`): replay đã xoá session nên
///    `releaseSuppressedButtons` không thấy được — không flush sẽ để lại DOWN mồ côi → drag dính.
public struct ReleaseOnTeardown: Equatable, Sendable {
    public let buttonsToRelease: [MouseButton]
    public let deferredReplayUpCount: Int

    public init(buttonsHoldingDown: [MouseButton], deferredReplayUpCount: Int) {
        buttonsToRelease = MouseButton.allCases.filter { buttonsHoldingDown.contains($0) }
        self.deferredReplayUpCount = Swift.max(0, deferredReplayUpCount)
    }

    public init(ledger: PressLedger, deferredReplayUpCount: Int) {
        self.init(buttonsHoldingDown: ledger.buttonsHoldingDown, deferredReplayUpCount: deferredReplayUpCount)
    }

    /// Replay UP đang hoãn phải được flush ngay trong teardown, không chờ hết 40ms (I2 + I10).
    public var flushesDeferredReplayUps: Bool {
        deferredReplayUpCount > 0
    }

    /// Không nút nào đang giữ và không replay nào đang hoãn → không spam reset.
    public var isNoop: Bool {
        buttonsToRelease.isEmpty && deferredReplayUpCount == 0
    }
}
