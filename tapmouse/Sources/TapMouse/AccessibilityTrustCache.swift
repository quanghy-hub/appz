import AppzPermissions
import Foundation
import TapMouseCore

// MARK: - AccessibilityTrustCache

/// Cache kết quả `AXIsProcessTrusted()` để tránh gọi IPC trên mỗi event trong hot path.
/// Cache được làm mới (a) khi nhận notification của hệ thống, (b) qua fallback timer 2 giây,
/// (c) khi tap khởi động và khi tap báo bị vô hiệu hoá.
///
/// Tất cả truy cập đều trên main thread (cùng run loop với event tap).
final class AccessibilityTrustCache {
    // MARK: - Provider (injectable cho tests)

    /// Closure kiểm tra quyền Accessibility. Default = `MacPermissionType.accessibility.isGranted`.
    var provider: () -> Bool

    // MARK: - State

    private(set) var isGranted: Bool = false

    // MARK: - Scheduler

    private let scheduler: Scheduler
    private var fallbackTimerTask: ScheduledTask?

    // MARK: - Init

    init(
        scheduler: Scheduler = MainQueueScheduler.shared,
        provider: @escaping () -> Bool = { MacPermissionType.accessibility.isGranted }
    ) {
        self.scheduler = scheduler
        self.provider = provider
        // A5: khởi tạo isGranted ngay để không bao giờ sai từ false → true khi start() chưa được gọi.
        refresh()
    }

    // MARK: - Lifecycle

    /// Gọi một lần khi tap khởi động; đăng ký notification và bắt đầu fallback timer.
    func start() {
        refresh()
        scheduleFallbackTimer()
        registerSystemNotification()
    }

    /// Dừng fallback timer và huỷ đăng ký notification (gọi khi tap dừng).
    func stop() {
        fallbackTimerTask?.cancel()
        fallbackTimerTask = nil
        removeSystemNotification()
    }

    // MARK: - Refresh

    /// Làm mới cache bằng cách gọi provider một lần duy nhất.
    func refresh() {
        isGranted = provider()
    }

    // MARK: - Private: Notification

    private var notificationObserver: (any NSObjectProtocol)?

    private func registerSystemNotification() {
        removeSystemNotification()
        // "com.apple.accessibility.api" được phát khi trạng thái Accessibility thay đổi.
        let center = DistributedNotificationCenter.default()
        let name = Notification.Name("com.apple.accessibility.api")
        // Observer và mọi truy cập chỉ chạy trên main queue — cùng luồng với event tap,
        // không có data race; `nonisolated(unsafe)` báo cho Swift 6 biết.
        nonisolated(unsafe) weak let weakSelf: AccessibilityTrustCache? = self
        let obs = center.addObserver(
            forName: name,
            object: nil,
            queue: .main
        ) { _ in
            weakSelf?.refresh()
        }
        notificationObserver = obs
    }

    private func removeSystemNotification() {
        if let obs = notificationObserver {
            DistributedNotificationCenter.default().removeObserver(obs)
            notificationObserver = nil
        }
    }

    // MARK: - Private: Fallback timer

    private func scheduleFallbackTimer() {
        fallbackTimerTask?.cancel()
        fallbackTimerTask = scheduler.schedule(after: 2.0) { [weak self] in
            self?.refresh()
            self?.scheduleFallbackTimer()
        }
    }
}
