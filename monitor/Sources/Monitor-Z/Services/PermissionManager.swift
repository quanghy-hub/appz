import AppKit
import AppzPermissions
import Combine
import Foundation
import OSLog
import SwiftUI

/// Centralized manager for macOS system permissions required by Monitor-Z.
/// Uses the shared AppzPermissions engine under the hood.
@MainActor
public final class PermissionManager: ObservableObject {
    public static let shared = PermissionManager()

    public let coordinator: PermissionCoordinator

    public static let accessibilityItem = PermissionItem(
        id: "accessibility",
        type: .accessibility,
        title: "Quyền Trợ năng (Accessibility)",
        description: "Bắt buộc để nhận diện phím Media toàn cục khi điều khiển nhạc.",
        iconSystemName: "hand.point.up.braille.fill",
        isRequired: true
    )

    public static let automationItem = PermissionItem(
        id: "automation",
        type: .automation(),
        title: "Tự động hóa (Automation / AppleScript)",
        description: "Điều khiển nhạc trên Spotify, Apple Music hoặc trình duyệt.",
        iconSystemName: "applescript.fill",
        isRequired: false
    )

    public static let screenCaptureItem = PermissionItem(
        id: "screenCapture",
        type: .screenCapture,
        title: "Quay màn hình & Thu âm hệ thống (Screen Recording)",
        description: "Bắt buộc để mixer volume theo từng ứng dụng bắt được âm thanh của app.",
        iconSystemName: "screencapture",
        isRequired: false
    )

    public static let accessibilitySettingsURL =
        URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!
    public static let automationSettingsURL =
        URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!

    public var isAccessibilityGranted: Bool {
        coordinator.isGranted(for: Self.accessibilityItem)
    }

    public var isAutomationGranted: Bool {
        coordinator.isGranted(for: Self.automationItem)
    }

    public var isAllRequiredGranted: Bool {
        coordinator.allRequiredGranted
    }

    public var lastCheckTime: Date {
        coordinator.lastCheckTime
    }

    public var onAccessibilityGranted: (() -> Void)? {
        get { coordinator.onAllRequiredGranted }
        set { coordinator.onAllRequiredGranted = newValue }
    }

    public var onPermissionsChanged: (() -> Void)? {
        get { coordinator.onPermissionsChanged }
        set { coordinator.onPermissionsChanged = newValue }
    }

    public init() {
        let appIdentity = AppIdentity(
            name: "Monitor-Z",
            subtitle: "Để bắt sự kiện phím Media và điều khiển trình phát nhạc mượt mà, vui lòng cấp quyền cho Monitor-Z.",
            iconSystemName: "gauge.with.dots.needle.bottom.50percent",
            gradientColors: [Color.cyan.opacity(0.8), Color.blue.opacity(0.9)]
        )
        coordinator = PermissionCoordinator(
            appIdentity: appIdentity,
            items: [Self.accessibilityItem, Self.automationItem, Self.screenCaptureItem]
        )
    }

    public var isScreenCaptureGranted: Bool {
        coordinator.isGranted(for: Self.screenCaptureItem)
    }

    public func openScreenCaptureSettings() {
        coordinator.openSettings(for: Self.screenCaptureItem)
    }

    @discardableResult
    public func checkPermissions(notifyIfChanged: Bool = true) -> (accessibility: Bool, automation: Bool) {
        coordinator.checkPermissions(notifyIfChanged: notifyIfChanged)
        return (isAccessibilityGranted, isAutomationGranted)
    }

    public func openAccessibilitySettings() {
        coordinator.openSettings(for: Self.accessibilityItem)
    }

    public func startMonitoring(interval: TimeInterval = 0.8) {
        coordinator.startMonitoring(interval: interval)
    }

    public func stopMonitoring() {
        coordinator.stopMonitoring()
    }
}
