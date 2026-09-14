import AppKit
import AppzPermissions
import SwiftUI

public struct PermissionView: View {
    @ObservedObject var permissionManager: PermissionManager
    private let onClose: (() -> Void)?

    public init(permissionManager: PermissionManager = .shared, onClose: (() -> Void)? = nil) {
        self.permissionManager = permissionManager
        self.onClose = onClose
    }

    public var body: some View {
        AppzPermissionView(coordinator: permissionManager.coordinator, onClose: onClose)
    }
}
