import AppKit
import AppzFoundation
import Combine
import Foundation

@MainActor
public final class PermissionCoordinator: ObservableObject {
    public let appIdentity: AppIdentity
    public let items: [PermissionItem]
    private let checker: any PermissionChecking
    /// Mở System Settings; nil = dùng `NSWorkspace.shared.open`. Test inject để không mở app thật.
    private let openSystemSettings: ((URL) -> Void)?

    @Published public private(set) var grantedStates: [String: Bool] = [:]
    @Published public private(set) var isMonitoring: Bool = false
    /// Không @Published: đổi ở mỗi nhịp kiểm tra, publish sẽ bắt mọi view theo dõi vẽ lại dù quyền không đổi.
    public private(set) var lastCheckTime: Date = .distantPast
    /// Chu kỳ của vòng theo dõi đang chạy (nil khi không theo dõi).
    private(set) var monitoringInterval: TimeInterval?

    public var onAllRequiredGranted: (() -> Void)?
    public var onPermissionsChanged: (() -> Void)?

    private var monitoringTask: Task<Void, Never>?
    private var monitoringID: UUID?
    private var notificationObservers: [NSObjectProtocol] = []

    public var allRequiredGranted: Bool {
        for item in items where item.isRequired {
            if grantedStates[item.id] != true {
                return false
            }
        }
        return true
    }

    public var anyMissing: Bool {
        !allRequiredGranted
    }

    public init(
        appIdentity: AppIdentity,
        items: [PermissionItem],
        checker: any PermissionChecking = SystemPermissionChecker(),
        openSystemSettings: ((URL) -> Void)? = nil
    ) {
        self.appIdentity = appIdentity
        self.items = items
        self.checker = checker
        self.openSystemSettings = openSystemSettings

        checkPermissions(notifyIfChanged: false)
        setupLifecycleObservers()
        if anyMissing {
            startMonitoring()
        }
    }

    isolated deinit {
        monitoringTask?.cancel()
        // Remove the block-based NotificationCenter observers we stored in
        // notificationObservers so they don't outlive this coordinator.
        for token in notificationObservers {
            NotificationCenter.default.removeObserver(token)
        }
    }

    public func isGranted(for item: PermissionItem) -> Bool {
        grantedStates[item.id] ?? false
    }

    public func isGranted(for type: MacPermissionType) -> Bool {
        checker.isGranted(for: type)
    }

    public func checkPermissions(notifyIfChanged: Bool = true) {
        var changed = false
        var newStates: [String: Bool] = [:]

        for item in items {
            let granted = checker.isGranted(for: item.type)
            let prev = grantedStates[item.id]
            newStates[item.id] = granted
            if prev != nil, prev != granted {
                changed = true
            }
        }

        if newStates != grantedStates {
            grantedStates = newStates
        }
        lastCheckTime = Date()

        if changed, notifyIfChanged {
            onPermissionsChanged?()
            if allRequiredGranted {
                onAllRequiredGranted?()
            }
        }
    }

    public func requestPermission(for item: PermissionItem) {
        checker.request(for: item.type)
        // Đã có quyền (hoặc đang chạy test) thì không mở System Settings: mở chỉ để người dùng bật tay khi còn thiếu.
        if !checker.isGranted(for: item.type) {
            openSettings(for: item)
        } else {
            checkPermissions(notifyIfChanged: true)
        }
        startMonitoring(interval: 0.8)
    }

    public func openSettings(for item: PermissionItem) {
        let url = item.type.defaultSettingsURL
        if let openSystemSettings {
            openSystemSettings(url)
            return
        }
        // Không tự mở System Settings trong lúc chạy `swift test`.
        guard !AppInstanceGuard.isRunningTests else { return }
        NSWorkspace.shared.open(url)
    }

    /// Số nanosecond giữa hai nhịp kiểm tra quyền. Khoảng âm/không hợp lệ được kẹp về 0 thay vì trap.
    static func monitoringSleepNanoseconds(for interval: TimeInterval) -> UInt64 {
        guard interval.isFinite, interval > 0 else { return 0 }
        let clamped = min(interval, 3600)
        return UInt64(clamped * 1_000_000_000)
    }

    public func startMonitoring(interval: TimeInterval = 1.0) {
        if monitoringTask != nil {
            // Đang theo dõi chậm hơn mức được yêu cầu (ví dụ vòng 2s sau khi đóng cửa sổ quyền) thì chạy lại nhanh hơn.
            guard let current = monitoringInterval, interval < current else { return }
            stopMonitoring()
        }
        monitoringInterval = interval
        isMonitoring = true
        let monitoringID = UUID()
        self.monitoringID = monitoringID
        let sleepNanoseconds = Self.monitoringSleepNanoseconds(for: interval)

        monitoringTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: sleepNanoseconds)
                guard !Task.isCancelled, let self else { break }
                checkPermissions(notifyIfChanged: true)
                if allRequiredGranted {
                    break
                }
            }
            guard let self, self.monitoringID == monitoringID else { return }
            isMonitoring = false
            monitoringTask = nil
            self.monitoringID = nil
            monitoringInterval = nil
        }
    }

    public func stopMonitoring() {
        monitoringTask?.cancel()
        monitoringTask = nil
        monitoringID = nil
        monitoringInterval = nil
        isMonitoring = false
    }

    private func setupLifecycleObservers() {
        let didBecomeActive = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.checkPermissions(notifyIfChanged: true)
            }
        }

        let willBecomeActive = NotificationCenter.default.addObserver(
            forName: NSApplication.willBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.checkPermissions(notifyIfChanged: true)
            }
        }

        notificationObservers = [didBecomeActive, willBecomeActive]
    }
}
