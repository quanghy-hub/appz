import Foundation

/// Việc đã hẹn giờ, hủy được.
public protocol ScheduledTask: AnyObject {
    func cancel()
}

/// Hẹn việc chạy sau một khoảng thời gian. Mọi callback chạy trên main thread (event tap gắn vào main run loop).
/// Code runtime nhận `Scheduler` qua tham số thay vì gọi thẳng `DispatchQueue.main`/`Thread.sleep`,
/// nhờ đó test điều khiển thời gian bằng `ManualScheduler` mà không phải chờ thật.
public protocol Scheduler: AnyObject {
    @discardableResult
    func schedule(after delay: TimeInterval, _ work: @escaping () -> Void) -> ScheduledTask
}

/// Bản chạy thật: hẹn qua `DispatchQueue.main`.
public final class MainQueueScheduler: Scheduler, Sendable {
    public static let shared = MainQueueScheduler()

    public init() {}

    private final class Task: ScheduledTask {
        let item: DispatchWorkItem

        init(_ item: DispatchWorkItem) {
            self.item = item
        }

        func cancel() {
            item.cancel()
        }
    }

    @discardableResult
    public func schedule(after delay: TimeInterval, _ work: @escaping () -> Void) -> ScheduledTask {
        // Gọi và chạy đều trên main thread nên không có data race; Swift 6 chỉ cần được báo rõ.
        nonisolated(unsafe) let work = work
        let item = DispatchWorkItem { work() }
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
        return Task(item)
    }
}

/// Bản dành cho test: thời gian chỉ trôi khi gọi `advance(by:)`.
public final class ManualScheduler: Scheduler {
    private final class Task: ScheduledTask {
        let due: TimeInterval
        let sequence: Int
        var work: (() -> Void)?

        init(due: TimeInterval, sequence: Int, work: @escaping () -> Void) {
            self.due = due
            self.sequence = sequence
            self.work = work
        }

        func cancel() {
            work = nil
        }
    }

    public private(set) var now: TimeInterval = 0
    private var tasks: [Task] = []
    private var nextSequence = 0

    public init() {}

    /// Số việc còn chờ (không tính việc đã hủy hay đã chạy).
    public var pendingCount: Int {
        tasks.count(where: { $0.work != nil })
    }

    @discardableResult
    public func schedule(after delay: TimeInterval, _ work: @escaping () -> Void) -> ScheduledTask {
        let task = Task(due: now + max(0, delay), sequence: nextSequence, work: work)
        nextSequence += 1
        tasks.append(task)
        return task
    }

    /// Cho thời gian trôi `interval` giây, chạy mọi việc đến hạn theo thứ tự (hạn, thứ tự hẹn).
    /// Việc mới được hẹn trong lúc chạy mà cũng đến hạn trong khoảng này sẽ chạy luôn.
    public func advance(by interval: TimeInterval) {
        let target = now + interval
        while let next = tasks
            .filter({ $0.work != nil && $0.due <= target })
            .min(by: { ($0.due, $0.sequence) < ($1.due, $1.sequence) })
        {
            now = max(now, next.due)
            let work = next.work
            next.work = nil
            tasks.removeAll(where: { $0 === next })
            work?()
        }
        now = target
        tasks.removeAll(where: { $0.work == nil })
    }
}
