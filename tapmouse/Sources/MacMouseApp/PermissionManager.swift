import AppKit
import AppzPermissions
import ApplicationServices
import Combine
import Foundation
import IOKit
import MacMouseCore
import SwiftUI

private func appLog(_ message: String) {
    NSLog("[TapMouse] %@", message)
    fputs("[TapMouse] \(message)\n", stderr)
    TapMouseFileLog.shared.write(message)
}

/// Centralized manager for macOS system permissions required by TapMouse.
/// Uses the shared AppzPermissions engine under the hood.
@MainActor
public final class PermissionManager: ObservableObject {
    public static let shared = PermissionManager()

    public let coordinator: PermissionCoordinator

    public static let accessibilityItem = PermissionItem(
        id: "accessibility",
        type: .accessibility,
        title: "Quyền Trợ năng (Accessibility)",
        description: "Bắt buộc để TapMouse chặn và tái định nghĩa các nút chuột phụ, phím tắt và thao tác cuộn.",
        iconSystemName: "hand.point.up.braille.fill",
        isRequired: true
    )

    public static let inputMonitoringItem = PermissionItem(
        id: "inputMonitoring",
        type: .inputMonitoring,
        title: "Giám sát đầu vào (Input Monitoring)",
        description: "Khuyến nghị bổ trợ giúp nhận diện tổ hợp phím phụ và phản hồi cử chỉ Trackpad tức thì.",
        iconSystemName: "keyboard.fill",
        isRequired: false
    )

    public static let accessibilitySettingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!
    public static let inputMonitoringSettingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent")!

    public var isAccessibilityGranted: Bool {
        coordinator.isGranted(for: Self.accessibilityItem)
    }

    public var isInputMonitoringGranted: Bool {
        coordinator.isGranted(for: Self.inputMonitoringItem)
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
            name: "TapMouse",
            subtitle: "Để nhận diện nút chuột và cử chỉ Trackpad mượt mà, vui lòng cấp quyền cho TapMouse.",
            iconSystemName: "magicmouse.fill",
            gradientColors: [Color.blue.opacity(0.8), Color.purple.opacity(0.8)]
        )
        self.coordinator = PermissionCoordinator(
            appIdentity: appIdentity,
            items: [Self.accessibilityItem, Self.inputMonitoringItem]
        )
    }

    @discardableResult
    public func checkPermissions(notifyIfChanged: Bool = true) -> (accessibility: Bool, inputMonitoring: Bool) {
        let prevAccessibility = isAccessibilityGranted
        coordinator.checkPermissions(notifyIfChanged: notifyIfChanged)
        let currAccessibility = isAccessibilityGranted
        if !prevAccessibility && currAccessibility {
            appLog("Permission status changed: Accessibility=Granted")
        }
        return (currAccessibility, isInputMonitoringGranted)
    }

    public func promptForAccessibility() {
        coordinator.requestPermission(for: Self.accessibilityItem)
    }

    public func promptForInputMonitoring() {
        coordinator.requestPermission(for: Self.inputMonitoringItem)
    }

    public func openAccessibilitySettings() {
        coordinator.openSettings(for: Self.accessibilityItem)
    }

    public func openInputMonitoringSettings() {
        coordinator.openSettings(for: Self.inputMonitoringItem)
    }

    public func startMonitoring(interval: TimeInterval = 1.0) {
        coordinator.startMonitoring(interval: interval)
    }

    public func stopMonitoring() {
        coordinator.stopMonitoring()
    }
}
