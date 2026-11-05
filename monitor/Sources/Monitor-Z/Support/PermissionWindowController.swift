import AppKit
import AppzPermissions

/// G3: Collapsed duplicate entry points into a single static show().
@MainActor
public enum PermissionWindowController {
    public static func show() {
        AppzPermissionWindowController.show(coordinator: PermissionManager.shared.coordinator)
    }
}
