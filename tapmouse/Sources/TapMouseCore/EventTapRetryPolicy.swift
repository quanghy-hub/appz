import Foundation

/// Chính sách thử lại thuần (pure) cho việc tạo event tap và cho việc bật lại tap sau
/// `tapDisabledByTimeout`. Tách khỏi runtime để test được mà không cần CGEvent/run loop thật.
///
/// Trước đây `CGEvent.tapCreate` fail là im lặng bỏ qua (không retry) nhưng runtime vẫn log
/// "Event tap started"; và tap bị macOS tắt vì timeout được bật lại ngay lập tức (dễ rơi vào
/// vòng lặp nóng: callback chậm → tắt → bật ngay → tắt tiếp).
public struct EventTapRetryPolicy: Equatable, Sendable {
    /// Tổng số lần thử (kể cả lần đầu).
    public var maximumAttempts: Int
    /// Delay trước mỗi lần thử lại. Phần tử cuối được dùng lại nếu `maximumAttempts` lớn hơn.
    public var delays: [TimeInterval]

    public static let `default` = EventTapRetryPolicy()

    public init(maximumAttempts: Int = 3, delays: [TimeInterval] = [0.25, 0.5, 1.0]) {
        self.maximumAttempts = max(1, maximumAttempts)
        self.delays = delays
    }

    /// Delay trước lần thử kế tiếp sau khi lần thử thứ `failedAttempt` (1-based) thất bại.
    /// `nil` = đã hết lượt, không thử lại nữa.
    public func delay(afterFailedAttempt failedAttempt: Int) -> TimeInterval? {
        guard failedAttempt >= 1, failedAttempt < maximumAttempts, !delays.isEmpty else {
            return nil
        }
        let index = min(failedAttempt - 1, delays.count - 1)
        return max(0, delays[index])
    }

    /// Backoff luỹ thừa có trần cho việc bật lại event tap sau `tapDisabledByTimeout`:
    /// 0.25s, 0.5s, 1s, 2s, 4s (trần)…
    public static func reEnableDelay(
        attempt: Int,
        base: TimeInterval = 0.25,
        cap: TimeInterval = 4.0
    ) -> TimeInterval {
        guard attempt >= 1 else {
            return base
        }
        let exponent = min(attempt - 1, 8)
        let delay = base * pow(2, Double(exponent))
        return min(delay, cap)
    }
}
