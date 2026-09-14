import AppKit
import ApplicationServices
import SwiftUI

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

            Button(action: {
                PermissionWindowController.shared.show()
            }) {
                Text("Cấp quyền")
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
        if !permissionManager.hasAccessibility && !permissionManager.hasScreenCapture {
            return "Cần cấp quyền Trợ năng & Ghi màn hình để dịch tức thì."
        } else if !permissionManager.hasAccessibility {
            return "Cần quyền Trợ năng để đọc chữ bôi đen."
        } else {
            return "Cần quyền Ghi màn hình để chụp & OCR."
        }
    }
}
