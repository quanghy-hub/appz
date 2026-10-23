import AppzFoundation
import Foundation

public enum MacPermissionType: Hashable, Sendable {
    case accessibility
    case screenCapture
    case inputMonitoring
    case automation(bundleIdentifier: String? = nil)

    public var defaultSettingsURL: URL {
        switch self {
        case .accessibility:
            SystemSettingsURLs.accessibility
        case .screenCapture:
            SystemSettingsURLs.screenCapture
        case .inputMonitoring:
            SystemSettingsURLs.inputMonitoring
        case .automation:
            SystemSettingsURLs.automation
        }
    }

    /// Trạng thái hiện tại, đọc trực tiếp từ hệ thống qua `SystemPermissionChecker` (không cache).
    /// Gọi được từ mọi luồng, kể cả event tap callback; UI nên dùng `PermissionCoordinator`.
    public var isGranted: Bool {
        SystemPermissionChecker().isGranted(for: self)
    }
}
