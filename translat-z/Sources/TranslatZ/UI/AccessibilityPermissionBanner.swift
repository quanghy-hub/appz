import AppKit
import ApplicationServices
import SwiftUI

@MainActor
enum AccessibilityPermissionStrings {
    static func description(hasAccessibility: Bool, hasScreenCapture: Bool) -> String {
        if !hasAccessibility, !hasScreenCapture {
            String(
                localized: "permission.accessibility_and_screen_recording",
                defaultValue: "Cần cấp quyền Trợ năng & Ghi màn hình để dịch tức thì."
            )
        } else if !hasAccessibility {
            String(
                localized: "permission.accessibility",
                defaultValue: "Cần quyền Trợ năng để đọc chữ bôi đen."
            )
        } else {
            String(
                localized: "permission.screen_recording",
                defaultValue: "Cần quyền Ghi màn hình để chụp & OCR."
            )
        }
    }

    static var grantButtonTitle: String {
        String(localized: "permission.grant", defaultValue: "Cấp quyền")
    }
}

struct AccessibilityPermissionBanner: View {
    @ObservedObject var manager: TranslationManager
    @ObservedObject private var permissionManager = PermissionManager.shared

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 11))
                .foregroundColor(.orange)

            Text(missingPermissionDescription)
                .font(.system(size: 10))
                .foregroundColor(.secondary)
                .lineLimit(1)

            Spacer()

            Button {
                PermissionWindowController.shared.show()
            } label: {
                Text(AccessibilityPermissionStrings.grantButtonTitle)
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(.accentColor)
            }
            .buttonStyle(.plain)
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
