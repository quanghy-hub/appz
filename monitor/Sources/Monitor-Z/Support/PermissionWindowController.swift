import AppKit
import AppzPermissions

@MainActor
public enum PermissionWindowController {
    public static func show() {
        AppzPermissionWindowController.show(coordinator: PermissionManager.shared.coordinator)
    }

    public static let shared = SharedAdapter()

    @MainActor
    public final class SharedAdapter {
        public func show() {
            AppzPermissionWindowController.show(coordinator: PermissionManager.shared.coordinator)
        }
    }
}
