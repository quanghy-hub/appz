import AppKit
import AppzUI
import SwiftUI

@MainActor
struct SettingsView: View {
    @StateObject var viewModel: SettingsViewModel
    @ObservedObject var permissionManager: PermissionManager

    init(viewModel: SettingsViewModel, permissionManager: PermissionManager) {
        _viewModel = StateObject(wrappedValue: viewModel)
        self.permissionManager = permissionManager
    }

    init(viewModel: SettingsViewModel) {
        self.init(viewModel: viewModel, permissionManager: .shared)
    }

    var body: some View {
        VStack(spacing: 0) {
            if !permissionManager.isAccessibilityGranted {
                PermissionWarningBanner(permissionManager: permissionManager)
            }

            HStack {
                Spacer()
                CustomSegmentedPicker(
                    selection: $viewModel.selectedSection,
                    items: [
                        .init(tag: .mouse, title: "Mouse", icon: "computermouse.fill"),
                        .init(tag: .trackpad, title: "Trackpad", icon: "hand.point.up.left.fill"),
                        .init(tag: .edge, title: "Edge Zones", icon: "square.split.diagonal.2x2"),
                        .init(tag: .tuning, title: "Tuning", icon: "slider.horizontal.3")
                    ]
                )
                .accessibilityLabel("Settings section")
                .accessibilityIdentifier("settings-section-picker")
                Spacer()
            }
            .padding(.vertical, 10)
            .background(Color(NSColor.windowBackgroundColor))

            Divider()

            Group {
                switch viewModel.selectedSection {
                case .mouse:
                    SettingsMouseView(viewModel: viewModel)
                case .trackpad:
                    SettingsTrackpadView(viewModel: viewModel)
                case .edge:
                    SettingsEdgeView(viewModel: viewModel)
                case .tuning:
                    SettingsTuningView(viewModel: viewModel)
                }
            }
            .background(Color(NSColor.windowBackgroundColor))
        }
        .frame(width: AppzPanelMetrics.standardSettingsWidth, height: AppzPanelMetrics.standardSettingsHeight)
        .onAppear {
            permissionManager.startMonitoring(interval: 1.0)
        }
        .onDisappear {
            permissionManager.stopMonitoring()
        }
    }
}

private struct PermissionWarningBanner: View {
    @ObservedObject var permissionManager: PermissionManager

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundColor(.orange)
                .font(.system(size: 16))

            VStack(alignment: .leading, spacing: 2) {
                Text("Chưa cấp quyền Trợ năng (Accessibility)")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.primary)

                Text("TapMouse cần quyền Trợ năng để nhận diện nút chuột và cử chỉ Trackpad.")
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
            }

            Spacer()

            Button("Mở Cài đặt") {
                permissionManager.openAccessibilitySettings()
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color.orange.opacity(0.12))
        .overlay(
            Rectangle()
                .frame(height: 1)
                .foregroundColor(Color.orange.opacity(0.25)),
            alignment: .bottom
        )
    }
}
