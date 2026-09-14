import AppKit
import AppzPermissions
import SwiftUI

@MainActor
public struct PermissionView: View {
    @ObservedObject var permissionManager: PermissionManager
    var onClose: (() -> Void)?

    public init(permissionManager: PermissionManager, onClose: (() -> Void)? = nil) {
        self.permissionManager = permissionManager
        self.onClose = onClose
    }

    public init(onClose: (() -> Void)? = nil) {
        self.permissionManager = .shared
        self.onClose = onClose
    }

    public var body: some View {
        AppzPermissionView(coordinator: permissionManager.coordinator, onClose: onClose)
    }
}
