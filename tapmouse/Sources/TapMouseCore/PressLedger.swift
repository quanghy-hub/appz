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
}
