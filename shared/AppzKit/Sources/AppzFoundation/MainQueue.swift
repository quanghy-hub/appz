import Foundation

/// Hoãn việc lên main queue cho các bộ điều khiển input chạy trên main thread (event tap gắn vào main run loop)
/// nhưng chưa đánh dấu `@MainActor`, như EventTapController hay ButtonClickActionRecognizer.
/// Swift 6 coi closure gửi lên `DispatchQueue.main` là chuyển `self` non-Sendable sang luồng khác; ở đây việc gọi
/// và việc chạy đều trên main thread nên không có data race.
public enum MainQueue {
    public static func async(_ work: @escaping () -> Void) {
        nonisolated(unsafe) let work = work
        DispatchQueue.main.async { work() }
    }

    public static func asyncAfter(_ delay: TimeInterval, _ work: @escaping () -> Void) {
        nonisolated(unsafe) let work = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { work() }
    }
}
