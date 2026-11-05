import AppKit
import AppzPermissions
import Foundation

/// Centralized manager for macOS system permissions required by Translat-Z.
/// Uses the shared AppzPermissions engine under the hood.
@MainActor
public final class PermissionManager: ObservableObject {
    public static let shared = PermissionManager()

    public let coordinator: PermissionCoordinator

    public static let screenCaptureItem = PermissionItem(
        id: "screenCapture",
        type: .screenCapture,
        title: "Ghi màn hình (Screen Recording)",
        description: "Cho phép chụp ảnh vùng màn hình để nhận diện chữ qua OCR.",
        iconSystemName: "rectangle.dashed.badge.record",
        isRequired: true
    )

    public static let accessibilityItem = PermissionItem(
        id: "accessibility",
        type: .accessibility,
        title: "Trợ năng (Accessibility)",
        description: "Cho phép tự động đọc nội dung văn bản đang được chọn/bôi đen.",
        iconSystemName: "hand.raised.fill",
        isRequired: true
    )

    public var hasScreenCapture: Bool {
        coordinator.isGranted(for: Self.screenCaptureItem)
    }

    public var hasAccessibility: Bool {
        coordinator.isGranted(for: Self.accessibilityItem)
    }

    public var isMonitoring: Bool {
        coordinator.isMonitoring
    }

    public var allGranted: Bool {
        coordinator.allRequiredGranted
    }

    public var anyMissing: Bool {
        coordinator.anyMissing
    }

    public convenience init() {
        self.init(checker: SystemPermissionChecker())
    }

    public init(checker: any PermissionChecking) {
        let appIdentity = AppIdentity(
            name: "Translat-Z",
            subtitle: "Để dịch trực tiếp chữ bôi đen và chụp màn hình OCR, vui lòng cấp các quyền dưới đây.",
            iconSystemName: "character.book.closed.fill",
            gradientColors: [.blue, .indigo]
        )
        coordinator = PermissionCoordinator(
            appIdentity: appIdentity,
            items: [Self.screenCaptureItem, Self.accessibilityItem],
            checker: checker
        )
    }

    public func checkPermissions() {
        coordinator.checkPermissions(notifyIfChanged: true)
    }

    public func startMonitoring(interval: TimeInterval = 0.8) {
        coordinator.startMonitoring(interval: interval)
    }

    public func stopMonitoring() {
        coordinator.stopMonitoring()
    }
}
