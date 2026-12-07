import AppKit
import AppzHub
import AppzPermissions
import AppzUI
import SwiftUI

/// Window/content sizing for the settings screen.
///
/// `SettingsWindowController` pins `NSWindow.minSize` to the shared settings minimum
/// (`AppzPanelMetrics.standardSettingsMinWidth` × `standardSettingsMinHeight`) while opening at the
/// 860×660 ideal size. The root view grows with the window and never demands less than the window
/// allows, so the two sizes cannot disagree (`SettingsUIRegressionTests` checks this).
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
            if !permissionManager.isAccessibilityGranted || !permissionManager.isInputMonitoringGranted {
                PermissionWarningBanner(permissionManager: permissionManager)
            }

            if let message = viewModel.inlineErrorMessage {
                InlineErrorBanner(message: message) {
                    viewModel.dismissInlineError()
                }
            }

            HStack {
                Spacer()
                Picker("Phần cài đặt", selection: $viewModel.selectedSection) {
                    ForEach(SettingsSection.allCases, id: \.self) { section in
                        Label(section.title, systemImage: section.icon)
                            .tag(section)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                .accessibilityLabel("Phần cài đặt")
                .accessibilityIdentifier("settings-section-picker")
                Spacer()
            }
            .padding(.vertical, AppzSettingsMetrics.rowSpacing)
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
                    SettingsAboutView()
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

private enum SettingsAboutItem: String, CaseIterable, Hashable {
    case about = "Giới thiệu TapMouse"
}

/// About tab, using the same split scaffold as the other four settings tabs.
private struct SettingsAboutView: View {
    @State private var selection: SettingsAboutItem? = .about

    var body: some View {
        AppzSettingsSplitLayout {
            AppzSettingsSidebarList(items: SettingsAboutItem.allCases, selection: $selection) { item in
                AppzSettingsSidebarRow(
                    title: item.rawValue,
                    subtitle: "Phiên bản \(AppMetadata.current().versionLine)",
                    icon: "info.circle"
                )
            }
        } detail: {
            AppzSettingsDetailHeader(
                title: "Giới thiệu TapMouse",
                subtitle: "Thông tin phiên bản, kiểm tra cập nhật và liên kết dự án."
            )

            AppzAboutCard(
                metadata: AppMetadata.current(),
                owner: "quanghy-hub",
                repo: "appz",
                tagPrefix: "tapmouse-"
            )
        }
    }
}

private struct PermissionWarningBanner: View {
    @ObservedObject var permissionManager: PermissionManager

    private var isAccessibilityGranted: Bool {
        permissionManager.isAccessibilityGranted
    }

    private var isInputMonitoringGranted: Bool {
        permissionManager.isInputMonitoringGranted
    }

    private var title: String {
        if !isAccessibilityGranted {
            return "Cần quyền Trợ năng"
        }
        return "Nên cấp quyền Giám sát đầu vào"
    }

    var body: some View {
        HStack(spacing: AppzSettingsMetrics.rowSpacing) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundColor(.orange)
                .font(.system(size: 16))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: AppzSettingsMetrics.rowSpacing) {
                Text(title)
                    .font(AppzSettingsMetrics.sectionFont)
                    .foregroundColor(.primary)

                Text("TapMouse cần các quyền này để nhận diện nút chuột và cử chỉ bàn di chuột.")
                    .font(AppzSettingsMetrics.captionFont)
                    .foregroundColor(.secondary)

                HStack(spacing: AppzSettingsMetrics.rowSpacing) {
                    PermissionStatusLabel(title: "Trợ năng", granted: isAccessibilityGranted, isRequired: true)
                    PermissionStatusLabel(title: "Giám sát đầu vào", granted: isInputMonitoringGranted, isRequired: false)
                }
            }

            Spacer()

            Button("Thiết lập quyền…") {
                AppzPermissionWindowController.show(coordinator: permissionManager.coordinator)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            .accessibilityLabel("Mở thiết lập quyền")
        }
        .padding(.horizontal, AppzSettingsMetrics.detailPadding)
        .padding(.vertical, AppzSettingsMetrics.rowSpacing)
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

private struct PermissionStatusLabel: View {
    let title: String
    let granted: Bool
    let isRequired: Bool

    private var statusText: String {
        if granted {
            return "Đã cấp"
        }
        return isRequired ? "Thiếu" : "Chưa cấp"
    }

    private var statusIcon: String {
        if granted {
            return "checkmark.circle.fill"
        }
        return isRequired ? "xmark.circle.fill" : "exclamationmark.circle.fill"
    }

    var body: some View {
        HStack(spacing: AppzSettingsMetrics.rowSpacing) {
            Image(systemName: statusIcon)
                .foregroundColor(granted ? .green : .orange)
            Text("\(title): \(statusText)")
        }
        .font(AppzSettingsMetrics.captionFont)
        .foregroundColor(.secondary)
    }
}

private struct InlineErrorBanner: View {
    let message: String
    let onDismiss: () -> Void

    var body: some View {
        HStack(spacing: AppzSettingsMetrics.rowSpacing) {
            Image(systemName: "exclamationmark.circle.fill")
                .foregroundColor(.orange)
                .accessibilityHidden(true)

            Text(message)
                .font(AppzSettingsMetrics.subtitleFont)
                .foregroundColor(.primary)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: AppzSettingsMetrics.rowSpacing)

            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(AppzSettingsMetrics.captionFont.weight(.semibold))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Bỏ qua lỗi")
        }
        .padding(.horizontal, AppzSettingsMetrics.detailPadding)
        .padding(.vertical, AppzSettingsMetrics.rowSpacing)
        .background(Color.orange.opacity(0.12))
        .overlay(
            Rectangle()
                .frame(height: 1)
                .foregroundColor(Color.orange.opacity(0.25)),
            alignment: .bottom
        )
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Lỗi: \(message)")
    }
}

extension SettingsSection {
    var title: String {
        switch self {
        case .mouse: "Chuột"
        case .trackpad: "Bàn di chuột"
        case .edge: "Vùng cạnh"
        case .tuning: "Tinh chỉnh"
        case .about: "Giới thiệu"
        }
    }

    var icon: String {
        switch self {
        case .mouse: "computermouse.fill"
        case .trackpad: "hand.point.up.left.fill"
        case .edge: "square.split.diagonal.2x2"
        case .tuning: "slider.horizontal.3"
        case .about: "info.circle"
        }
    }
}
