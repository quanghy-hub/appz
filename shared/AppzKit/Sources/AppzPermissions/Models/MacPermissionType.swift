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
            return SystemSettingsURLs.accessibility
        case .screenCapture:
            return SystemSettingsURLs.screenCapture
        case .inputMonitoring:
            return SystemSettingsURLs.inputMonitoring
        case .automation:
            return SystemSettingsURLs.automation
        }
    }

    /// Trạng thái hiện tại, đọc trực tiếp từ hệ thống qua `SystemPermissionChecker` (không cache).
    /// Gọi được từ mọi luồng, kể cả event tap callback; UI nên dùng `PermissionCoordinator`.
    public var isGranted: Bool {
        SystemPermissionChecker().isGranted(for: self)
    }
}
