import AppKit
import AppzHub
import AppzUI
import SwiftUI

/// Window/content sizing for the settings screen.
///
/// `SettingsWindowController` pins `NSWindow.minSize` to `AppDelegateHelpers.defaultMinimumSettingsSize`
/// while the SwiftUI root used to be a fixed 860×660 frame, which clipped at the window minimum.
/// The root view now grows with the window and never demands less than the window allows, so the two
/// sizes cannot disagree (`SettingsUIRegressionTests` checks this).
enum SettingsWindowLayout {
    /// Smallest content size = the smallest window size the controller allows.
    static var contentMinimumSize: CGSize {
        AppDelegateHelpers.defaultMinimumSettingsSize
    }

    /// Preferred (initial) content size, matching the shared design-system settings size.
    static var contentIdealSize: CGSize {
        CGSize(width: AppzPanelMetrics.standardSettingsWidth, height: AppzPanelMetrics.standardSettingsHeight)
    }

    /// Minimum height the SwiftUI root demands.
    ///
    /// Must stay 0. `NSWindow.minSize` is a *frame* size (titlebar included), so the content area at
    /// the minimum window size is shorter than `contentMinimumSize`. Demanding that height as a root
    /// minimum makes `NSHostingView` center and clip the oversized content: the top padding of the
    /// header disappears and the segmented picker loses its top edge.
    static let rootMinimumHeight: CGFloat = 0

    /// Leading inset of the section-picker header row.
    ///
    /// Must stay 0: the header spans the full window width, so the picker is centered on the window.
    /// Adding a leading inset to "center" it over the content column shifts it right by half the
    /// inset. If the picker ever needs to be centered on the content column, move the header into
    /// the right column instead of padding it.
    static let headerLeadingInset: CGFloat = 0
}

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
                        .init(tag: .tuning, title: "Tuning", icon: "slider.horizontal.3"),
                        .init(tag: .about, title: "About", icon: "info.circle")
                    ]
                )
                .accessibilityLabel("Settings section")
                .accessibilityIdentifier("settings-section-picker")
                Spacer()
            }
            .padding(.vertical, 10)
            .padding(.leading, SettingsWindowLayout.headerLeadingInset)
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
                case .about:
                    ScrollView {
                        AppzAboutCard(
                            metadata: AppMetadata.current(),
                            owner: "quanghy-hub",
                            repo: "appz",
                            tagPrefix: "tapmouse-"
                        )
                        .padding(16)
                    }
                }
            }
            .background(Color(NSColor.windowBackgroundColor))
        }
        .frame(
            minWidth: SettingsWindowLayout.contentMinimumSize.width,
            idealWidth: SettingsWindowLayout.contentIdealSize.width,
            maxWidth: .infinity
        )
        // No hard minimum height: `NSWindow.minSize` is a *frame* size, so the content area is
        // shorter than it by the titlebar. Demanding the frame height here made the hosting view
        // clip the top of the header (the segmented picker lost its top padding) at small sizes.
        .frame(
            minHeight: SettingsWindowLayout.rootMinimumHeight,
            idealHeight: SettingsWindowLayout.contentIdealSize.height,
            maxHeight: .infinity
        )
        .onAppear {
            permissionManager.startMonitoring(interval: 1.0)
        }
        .onDisappear {
            // The settings window hiding must NOT stop monitoring: accessibility permission state is
            // app-wide and monitored for the whole app lifetime. Only flush a coalesced config write.
            viewModel.flushPendingConfig()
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
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text("Accessibility permission required")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.primary)

                Text("TapMouse needs Accessibility access to recognize mouse buttons and trackpad gestures.")
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
            }

            Spacer()

            Button("Open System Settings") {
                permissionManager.openAccessibilitySettings()
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            .accessibilityLabel("Open Accessibility settings")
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
        .accessibilityElement(children: .contain)
    }
}
