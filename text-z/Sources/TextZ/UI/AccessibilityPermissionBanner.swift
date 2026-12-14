import AppKit
import ApplicationServices
import SwiftUI

@MainActor
enum AccessibilityPermissionStrings {
    static func description(hasAccessibility: Bool, hasScreenCapture: Bool) -> String {
        if !hasAccessibility, !hasScreenCapture {
            L10n.string("permission.accessibility_and_screen_recording")
        } else if !hasAccessibility {
            L10n.string("permission.accessibility")
        } else {
            L10n.string("permission.screen_recording")
        }
    }

    static var grantButtonTitle: String {
        L10n.string("permission.grant")
    }
}

struct AccessibilityPermissionBanner: View {
    @ObservedObject var manager: TranslationManager
    @ObservedObject private var permissionManager = PermissionManager.shared

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 12))
                .foregroundColor(.orange)

            Text(missingPermissionDescription)
                .font(.system(size: 12))
                .foregroundColor(.secondary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)

            Spacer()

            Button {
                PermissionWindowController.shared.show()
            } label: {
                Text(AccessibilityPermissionStrings.grantButtonTitle)
                    .font(.system(size: 11, weight: .semibold))
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(Color.orange.opacity(0.12))
        .cornerRadius(8)
    }

    private var missingPermissionDescription: String {
        AccessibilityPermissionStrings.description(
            hasAccessibility: permissionManager.hasAccessibility,
            hasScreenCapture: permissionManager.hasScreenCapture
        )
    }
}
