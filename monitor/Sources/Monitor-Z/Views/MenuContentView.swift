import AppKit
import AppzHub
import AppzPermissions
import AppzUI
import SwiftUI

struct MenuContentView: View {
    @EnvironmentObject var settingsVM: SettingsViewModel
    @EnvironmentObject var systemVM: SystemMonitorViewModel
    @ObservedObject var permissionManager: PermissionManager = .shared

    /// Measured height of the popup content; the ScrollView is clamped to what fits on screen.
    @State private var contentHeight: CGFloat = .greatestFiniteMagnitude

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                // MARK: - Permission Onboarding (required permissions only; preflight, no prompt)

                PermissionOnboardingView(manager: permissionManager)

                if !permissionManager.missingRequired.isEmpty {
                    Divider()
                }

                // MARK: - System Monitor

                SectionHeader(title: "Giám sát hệ thống")

                // CPU Row
                HStack(spacing: 8) {
                    Toggle("CPU", isOn: $settingsVM.showCPUBar)
                        .toggleStyle(.checkbox)
                        .frame(width: RowMetrics.toggleLabelWidth, alignment: .leading)

                    CircularColorWell(
                        color: $settingsVM.cpuBarColor,
                        isDisabled: !settingsVM.showCPUBar
                    )
                    .frame(width: RowMetrics.colorWellSize, height: RowMetrics.colorWellSize)

                    UsageBarPreview(
                        usage: systemVM.cpuUsage,
                        color: settingsVM.cpuBarColor
                    )
                }

                // RAM Row
                HStack(spacing: 8) {
                    Toggle("RAM", isOn: $settingsVM.showRAMBar)
                        .toggleStyle(.checkbox)
                        .frame(width: RowMetrics.toggleLabelWidth, alignment: .leading)

                    CircularColorWell(
                        color: $settingsVM.ramBarColor,
                        isDisabled: !settingsVM.showRAMBar
                    )
                    .frame(width: RowMetrics.colorWellSize, height: RowMetrics.colorWellSize)

                    UsageBarPreview(
                        usage: systemVM.ramUsage,
                        color: settingsVM.ramBarColor
                    )
                }

                // Battery Row (desktop Macs without a battery hide the toggle and color well)
                if systemVM.batteryHasBattery {
                    HStack(spacing: 8) {
                        Toggle("PIN", isOn: $settingsVM.showBatteryBar)
                            .toggleStyle(.checkbox)
                            .frame(width: RowMetrics.toggleLabelWidth, alignment: .leading)

                        CircularColorWell(
                            color: $settingsVM.batteryBarColor,
                            isDisabled: !settingsVM.showBatteryBar
                        )
                        .frame(width: RowMetrics.colorWellSize, height: RowMetrics.colorWellSize)

                        UsageBarPreview(
                            usage: systemVM.batteryLevel,
                            color: settingsVM.batteryBarColor,
                            useThresholdColoring: false,
                            suffix: systemVM.batteryIsCharging ? " ⚡" : ""
                        )
                    }
                }

                Divider()

                AudioMixerSectionView()
                BrowserAudioPermissionNotice(manager: permissionManager)
                ProcessAudioPermissionNotice(manager: permissionManager)

                Divider()

                MusicBlockerSectionView()

                Divider()

                // MARK: - Update Interval

                SectionHeader(title: "Chu kỳ cập nhật")

                Picker("Chu kỳ cập nhật", selection: $settingsVM.netSpeedUpdateInterval) {
                    ForEach(NetSpeedUpdateInterval.allCases) { interval in
                        Text(interval.displayName).tag(interval)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()

                Divider()

                // MARK: - Speed Unit

                SectionHeader(title: "Đơn vị tốc độ")

                Picker("Đơn vị tốc độ", selection: $settingsVM.speedUnit) {
                    ForEach(SpeedUnit.allCases) { unit in
                        Text(unit.displayName).tag(unit)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()

                Divider()

                // MARK: - About

                AppzAboutCard(
                    metadata: AppMetadata.current(),
                    owner: "quanghy-hub",
                    repo: "appz",
                    tagPrefix: "monitor-",
                    style: .plain
                )

                Divider()

                // MARK: - Actions

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        Toggle("Mở cùng macOS", isOn: $settingsVM.autoLaunchEnabled)
                            .toggleStyle(.checkbox)
                            .fixedSize()
                            .onChange(of: settingsVM.autoLaunchEnabled, initial: false) { oldState, newState in
                                logger.info("Toggle::StartAtLogin: oldState：\(oldState), newState: \(newState)")
                            }

                        Spacer()

                        Button("Quyền") {
                            PermissionOnboardingWindowController.show(manager: permissionManager)
                        }
                        .controlSize(.small)

                        Button("Activity Monitor") {
                            onClickOpenActivityMonitor()
                        }
                        .controlSize(.small)

                        Button("Thoát") {
                            NSApplication.shared.terminate(nil)
                        }
                        .controlSize(.small)
                    }
                    // G1: show error caption when start-at-login toggle fails
                    if let errorMsg = settingsVM.autoLaunchError {
                        Text(errorMsg)
                            .font(.caption)
                            .foregroundStyle(.red)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(14)
            .background(
                GeometryReader { proxy in
                    Color.clear.preference(key: PopupContentHeightKey.self, value: proxy.size.height)
                }
            )
        }
        .frame(width: AppzPanelMetrics.standardPopupWidth)
        .frame(height: min(max(contentHeight, 1), maxPopupHeight))
        .onPreferenceChange(PopupContentHeightKey.self) { height in
            contentHeight = height
        }
        .onAppear {
            // G8: MenuBarExtra windows are not in the regular activation chain;
            // activate() is required so NSTextField / NSAlert receive key events.
            NSApplication.shared.activate(ignoringOtherApps: true)
            // Preflight only: no OS prompt until the user presses Request Access.
            permissionManager.checkPermissions()
            if !permissionManager.missingRequired.isEmpty {
                permissionManager.startMonitoring(interval: 0.8)
            }
        }
    }

    /// Cap the popup to the usable part of the current screen so the menu never runs off-screen.
    private var maxPopupHeight: CGFloat {
        let visibleHeight = NSScreen.main?.visibleFrame.height ?? 900
        return max(240, visibleHeight - 100)
    }

    private func onClickOpenActivityMonitor() {
        let bundleID = "com.apple.ActivityMonitor"
        if let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true

            NSWorkspace.shared.openApplication(at: appURL,
                                               configuration: config,
                                               completionHandler: { _, error in
                                                   if let error {
                                                       logger
                                                           .warning(
                                                               "Open Activity Monitor failed: \(error.localizedDescription)"
                                                           )
                                                   } else {
                                                       logger.info("Open Activity Monitor succeeded.")
                                                   }
                                               })
        } else {
            logger.warning("Cannot find Activity Monitor.")
        }
    }
}

// MARK: - Popup sizing

private struct PopupContentHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

// MARK: - Color well

/// NSColorWell drawn as a small circle: the corner radius follows the current
/// height, so the swatch stays round at any size instead of turning into a capsule.
private final class RoundColorWell: NSColorWell {
    override var intrinsicContentSize: NSSize {
        NSSize(width: RowMetrics.colorWellSize, height: RowMetrics.colorWellSize)
    }

    override func layout() {
        super.layout()
        layer?.cornerRadius = bounds.height / 2
    }
}

private struct CircularColorWell: NSViewRepresentable {
    @Binding var color: Color
    var isDisabled: Bool = false

    func makeNSView(context: Context) -> NSColorWell {
        let colorWell = RoundColorWell()
        colorWell.colorWellStyle = .minimal
        colorWell.wantsLayer = true
        colorWell.layer?.masksToBounds = true
        colorWell.layer?.borderWidth = 1
        colorWell.layer?.borderColor = NSColor.separatorColor.cgColor
        colorWell.setContentHuggingPriority(.required, for: .horizontal)
        colorWell.setContentCompressionResistancePriority(.required, for: .horizontal)
        colorWell.color = NSColor(color)
        colorWell.target = context.coordinator
        colorWell.action = #selector(Coordinator.colorChanged(_:))
        return colorWell
    }

    func updateNSView(_ nsView: NSColorWell, context _: Context) {
        nsView.color = NSColor(color)
        nsView.isEnabled = !isDisabled
        nsView.alphaValue = isDisabled ? 0.35 : 1.0
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    class Coordinator: NSObject {
        var parent: CircularColorWell

        init(_ parent: CircularColorWell) {
            self.parent = parent
        }

        @MainActor @objc func colorChanged(_ sender: NSColorWell) {
            parent.color = Color(nsColor: sender.color)
        }
    }
}
