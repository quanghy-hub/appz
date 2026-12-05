import Foundation

// MARK: - GestureClassification

//
// Hàm phân loại cử chỉ thuần túy (pure): không phụ thuộc AppKit, CGEvent, hay bất kỳ trạng thái
// nào bên ngoài. Nhận vào giá trị đo lường (delta tọa độ, thời gian) và ngưỡng cài đặt;
// trả về quyết định phân loại. Dùng bởi RawTouchTrackpadRecognizer để tránh logic phân tán.

// MARK: - Value types

/// Chênh lệch tọa độ chuẩn hóa (0..1) của một ngón từ vị trí bắt đầu cử chỉ.
public struct ContactDelta: Sendable {
    public var dx: Double
    public var dy: Double

    public init(dx: Double, dy: Double) {
        self.dx = dx
        self.dy = dy
    }
}

/// Giới hạn di chuyển cho một tap: độ lệch tâm cực đại + ngưỡng cho phép.
/// Gom 2 tham số rời của `GestureClassification.isTap` lại (giữ nguyên hành vi).
public struct TapMovementLimits: Sendable, Equatable {
    /// Độ lệch tâm cực đại (normalized) trong cử chỉ.
    public var maxDisplacement: Double
    /// Ngưỡng di chuyển tối đa để vẫn còn là tap.
    public var movementThreshold: Double

    public init(maxDisplacement: Double, movementThreshold: Double) {
        self.maxDisplacement = maxDisplacement
        self.movementThreshold = movementThreshold
    }
}

/// Các ngưỡng nhận dạng swipe.
public struct SwipeThresholds: Sendable {
    /// Khoảng cách tối thiểu trung bình (0..1) để xác nhận là swipe.
    public var swipeDistance: Double
    /// Khoảng cách tối thiểu mỗi ngón (theo chiều dominant) để tính là đồng thuận.
    public var perFingerSwipeDistance: Double
    /// Tỉ số cần thiết giữa trục dominant và trục phụ (>= 1.0).
    public var axisDominanceRatio: Double

    public init(swipeDistance: Double, perFingerSwipeDistance: Double, axisDominanceRatio: Double) {
        self.swipeDistance = swipeDistance
        self.perFingerSwipeDistance = perFingerSwipeDistance
        self.axisDominanceRatio = axisDominanceRatio
    }
}

/// Hướng swipe đã xác nhận.
public enum SwipeDirection: Sendable, Equatable {
    case left
    case right
    case up
    case down
}

// MARK: - GestureClassification

public enum GestureClassification {
    // MARK: - Tap vs swipe

    /// Trả về `true` nếu cử chỉ được phân loại là tap (không phải swipe/longpress).
    ///
    /// - Parameters:
    ///   - duration: Thời gian từ khi bắt đầu (hoặc từ baseline di chuyển) đến khi kết thúc chạm.
    ///   - tapTimeout: Ngưỡng thời gian tối đa cho tap.
    ///   - movementExceededSlop: `true` nếu ngón tay đã vượt qua ngưỡng di chuyển trong khi chạm.
    ///   - limits: Độ lệch tâm cực đại (normalized) và ngưỡng di chuyển tối đa để vẫn còn là tap.
    ///   - gestureConsumed: `true` nếu cử chỉ đã được phân loại là swipe/longpress trước đó.
    public static func isTap(
        duration: TimeInterval,
        tapTimeout: TimeInterval,
        movementExceededSlop: Bool,
        limits: TapMovementLimits,
        gestureConsumed: Bool
    ) -> Bool {
        guard !gestureConsumed, duration <= tapTimeout, !movementExceededSlop,
              limits.maxDisplacement <= limits.movementThreshold
        else {
            return false
        }
        return true
    }

    // MARK: - Swipe axis

    /// Xác định trục dominant của swipe từ hai thành phần tuyệt đối.
    /// Trả về `nil` nếu không có trục nào đủ trội.
    ///
    /// - Parameters:
    ///   - absX: Giá trị tuyệt đối thành phần ngang (>= 0).
    ///   - absY: Giá trị tuyệt đối thành phần dọc (>= 0).
    ///   - dominanceRatio: Tỉ số tối thiểu giữa trục dominant và trục phụ.
    public static func swipeAxis(absX: Double, absY: Double, dominanceRatio: Double) -> SwipeAxis? {
        // Nếu cả hai đều bằng 0 thì không có trục dominant.
        guard absX > 0 || absY > 0 else { return nil }
        if absX >= absY * dominanceRatio {
            return .horizontal
        }
        if absY >= absX * dominanceRatio {
            return .vertical
        }
        return nil
    }

    // MARK: - Coherent multi-finger swipe

    /// Phân loại swipe đồng thuận nhiều ngón từ danh sách delta cá nhân.
    ///
    /// "Đồng thuận" nghĩa là: (1) trung bình đủ lớn, (2) mỗi ngón riêng lẻ cũng đi đúng chiều.
    /// Cho phép tối đa 1 ngón bị thiếu delta (ngón vừa chạm, chưa có baseline) khi
    /// peakFingerCount >= 3: `deltas.count >= max(2, peakFingerCount - 1)`.
    ///
    /// - Parameters:
    ///   - deltas: Danh sách delta của từng ngón từ vị trí bắt đầu.
    ///   - peakFingerCount: Số ngón nhiều nhất trong cử chỉ.
    ///   - thresholds: Các ngưỡng nhận dạng.
    /// - Returns: Hướng swipe nếu đủ điều kiện, `nil` nếu không.
    public static func coherentSwipeDirection(
        deltas: [ContactDelta],
        peakFingerCount: Int,
        thresholds: SwipeThresholds
    ) -> SwipeDirection? {
        // Cho phép tối đa 1 ngón thiếu delta khi có >= 3 ngón đỉnh điểm.
        guard deltas.count >= max(2, peakFingerCount - 1) else { return nil }

        let sumX = deltas.reduce(0.0) { $0 + $1.dx }
        let sumY = deltas.reduce(0.0) { $0 + $1.dy }
        let count = Double(max(deltas.count, 1))
        let avgX = sumX / count
        let avgY = sumY / count
        let absX = abs(avgX)
        let absY = abs(avgY)

        guard max(absX, absY) >= thresholds.swipeDistance,
              let axis = swipeAxis(absX: absX, absY: absY, dominanceRatio: thresholds.axisDominanceRatio)
        else {
            return nil
        }

        switch axis {
        case .horizontal:
            let sign: Double = avgX >= 0 ? 1 : -1
            // Mỗi ngón phải đi đúng chiều với biên độ đủ lớn.
            guard deltas.allSatisfy({ sign * $0.dx >= thresholds.perFingerSwipeDistance }) else {
                return nil
            }
            return avgX > 0 ? .right : .left
        case .vertical:
            let sign: Double = avgY >= 0 ? 1 : -1
            guard deltas.allSatisfy({ sign * $0.dy >= thresholds.perFingerSwipeDistance }) else {
                return nil
            }
            return avgY > 0 ? .up : .down
        }
    }
}

// MARK: - SwipeAxis (internal to module, reused by GestureClassification)

public enum SwipeAxis: Sendable, Equatable {
    case horizontal
    case vertical
}
