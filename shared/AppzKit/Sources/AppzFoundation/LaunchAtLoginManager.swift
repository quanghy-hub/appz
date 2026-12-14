import AppKit
import Combine
import Foundation
import os
import ServiceManagement

public enum LaunchAtLoginError: LocalizedError, Sendable {
    case registrationFailed(String)
    case unregistrationFailed(String)

    public var errorDescription: String? {
        switch self {
        case let .registrationFailed(message):
            "Failed to enable launch at login: \(message)"
        case let .unregistrationFailed(message):
            "Failed to disable launch at login: \(message)"
        }
    }
}

/// Dịch vụ đăng ký login item. Tách khỏi `SMAppService` để test được phần ánh xạ trạng thái.
public protocol LaunchAtLoginService {
    var status: SMAppService.Status { get }
    func register() throws
    func unregister() throws
}

/// Cài đặt mặc định: login item chính của app (`SMAppService.mainApp`).
public struct MainAppLoginItemService: LaunchAtLoginService {
    public init() {}

    public var status: SMAppService.Status {
        SMAppService.mainApp.status
    }

    public func register() throws {
        try SMAppService.mainApp.register()
    }

    public func unregister() throws {
        try SMAppService.mainApp.unregister()
    }
}

@MainActor
public final class LaunchAtLoginManager: ObservableObject {
    public static let shared = LaunchAtLoginManager()
    private nonisolated static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "com.appz.kit", category: "LaunchAtLogin")

    private let service: LaunchAtLoginService
    /// Token của observer; `nonisolated(unsafe)` để `deinit` (nonisolated) gỡ được observer.
    private nonisolated(unsafe) var activationObserver: NSObjectProtocol?
    private var lastActivationRefreshAt: Date = .distantPast

    /// Trạng thái quan sát được (UI tự cập nhật khi thay đổi). Chỉ `status == .enabled` mới là "đang bật".
    @Published public private(set) var isEnabled: Bool
    @Published public private(set) var status: SMAppService.Status

    /// `service` mặc định giữ nguyên hành vi cũ, chỉ thêm tham số để test.
    public init(service: LaunchAtLoginService = MainAppLoginItemService()) {
        self.service = service
        status = service.status
        isEnabled = service.status == .enabled
        // User có thể đổi login item trong System Settings: đọc lại mỗi lần app được kích hoạt lại.
        activationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.refreshFromActivation()
            }
        }
    }

    deinit {
        if let activationObserver {
            NotificationCenter.default.removeObserver(activationObserver)
        }
    }

    /// Đọc lại trạng thái thật từ hệ thống (ví dụ sau khi user bật/tắt trong System Settings).
    public func refresh() {
        status = service.status
        isEnabled = status == .enabled
        lastActivationRefreshAt = Date()
    }

    /// Refresh từ sự kiện kích hoạt app: debounce tối thiểu 1s để kích hoạt dồn dập không đọc
    /// `SMAppService` liên tục. `refresh()` công khai vẫn đọc ngay.
    private func refreshFromActivation() {
        guard Date().timeIntervalSince(lastActivationRefreshAt) >= 1 else { return }
        refresh()
    }

    public func setEnabled(_ enabled: Bool) throws {
        try Self.apply(enabled: enabled, to: service)
        refresh()
    }

    public func openSystemLoginItemsSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: - Static (không cần instance, dùng cho app khác qua `LaunchAtLoginManager.isAppServiceEnabled`)

    public nonisolated static var isAppServiceEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    public nonisolated static func setAppServiceEnabled(_ enabled: Bool) throws {
        try apply(enabled: enabled, to: MainAppLoginItemService())
    }

    /// Đăng ký/hủy đăng ký login item. Điều kiện chỉ còn `status != .enabled` (bỏ điều kiện chết
    /// `status == .notFound || status == .notRegistered || status != .enabled`), không lồng `if` để SwiftFormat
    /// `nestedIf` không báo lỗi.
    nonisolated static func apply(enabled: Bool, to service: LaunchAtLoginService) throws {
        let currentStatus = service.status
        do {
            if enabled, currentStatus == .requiresApproval {
                // Đang chờ người dùng duyệt trong System Settings: đăng ký lại vô ích và có thể ném lỗi.
                // No-op tại đây; trạng thái pending vẫn lộ qua `status`/`isEnabled` (false) cho UI.
                logger.info("LaunchAtLogin already awaiting approval; not re-registering")
            } else if enabled, currentStatus != .enabled {
                try service.register()
            } else if !enabled, currentStatus == .enabled || currentStatus == .requiresApproval {
                try service.unregister()
            }
        } catch {
            let osStatus = (error as NSError).code
            let description = error.localizedDescription
            let statusText = describe(currentStatus)
            logger.error("LaunchAtLogin failed: enabled=\(enabled), status=\(statusText, privacy: .public), OSStatus=\(osStatus), error=\(description)")
            let message = "\(description) (OSStatus \(osStatus))"
            if enabled {
                throw LaunchAtLoginError.registrationFailed(message)
            }
            throw LaunchAtLoginError.unregistrationFailed(message)
        }

        // Log trạng thái THẬT sau khi thao tác, ví dụ `.requiresApproval` vẫn chưa phải "đã bật".
        let finalStatus = service.status
        let finalStatusText = describe(finalStatus)
        logger.info("LaunchAtLogin updated: requested=\(enabled), final status=\(finalStatusText, privacy: .public)")
    }

    /// Mô tả `SMAppService.Status` để log (SMAppService.Status không in ra tên ca rõ ràng).
    nonisolated static func describe(_ status: SMAppService.Status) -> String {
        switch status {
        case .enabled: "enabled"
        case .notRegistered: "notRegistered"
        case .notFound: "notFound"
        case .requiresApproval: "requiresApproval"
        @unknown default: "unknown(\(status.rawValue))"
        }
    }
}
