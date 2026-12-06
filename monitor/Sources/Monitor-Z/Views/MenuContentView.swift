import AppzHub
import AppzPermissions
import AppzUI
import SwiftUI

struct MenuContentView: View {
    @EnvironmentObject var settingsVM: SettingsViewModel
    @EnvironmentObject var systemVM: SystemMonitorViewModel
    @ObservedObject var permissionManager: PermissionManager = .shared

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // MARK: - Permission Onboarding (required permissions only; preflight, no prompt)

            PermissionOnboardingView(manager: permissionManager)

            if !permissionManager.missingRequired.isEmpty {
                Divider()
            }

            // MARK: - System Monitor

            SectionHeader(title: "System Monitor")

            // CPU Row
            HStack(spacing: 8) {
                Toggle("CPU", isOn: $settingsVM.showCPUBar)
                    .toggleStyle(.checkbox)
                    .frame(width: 52, alignment: .leading)

                CircularColorWell(
                    color: $settingsVM.cpuBarColor,
                    isDisabled: !settingsVM.showCPUBar
                )
                .frame(width: 16, height: 16)

                UsageBarPreview(
                    usage: systemVM.cpuUsage,
                    color: settingsVM.cpuBarColor
                )
            }

            // RAM Row
            HStack(spacing: 8) {
                Toggle("RAM", isOn: $settingsVM.showRAMBar)
                    .toggleStyle(.checkbox)
                    .frame(width: 52, alignment: .leading)

                CircularColorWell(
                    color: $settingsVM.ramBarColor,
                    isDisabled: !settingsVM.showRAMBar
                )
                .frame(width: 16, height: 16)

                UsageBarPreview(
                    usage: systemVM.ramUsage,
                    color: settingsVM.ramBarColor
                )
            }

            // Battery Row
            HStack(spacing: 8) {
                Toggle("BAT", isOn: $settingsVM.showBatteryBar)
                    .toggleStyle(.checkbox)
                    .frame(width: 52, alignment: .leading)

                CircularColorWell(
                    color: $settingsVM.batteryBarColor,
                    isDisabled: !settingsVM.showBatteryBar
                )
                .frame(width: 16, height: 16)

                UsageBarPreview(
                    usage: systemVM.batteryLevel,
                    color: settingsVM.batteryBarColor,
                    useThresholdColoring: false,
                    suffix: systemVM.batteryIsCharging ? " ⚡" : ""
                )
            }

            Divider()

            AudioMixerSectionView()
            BrowserAudioPermissionNotice(manager: permissionManager)
            ProcessAudioPermissionNotice(manager: permissionManager)

            Divider()

            MusicBlockerSectionView()

            Divider()

            // MARK: - Update Interval

            SectionHeader(title: "Update Interval")

            HStack(spacing: 4) {
                ForEach(NetSpeedUpdateInterval.allCases) { interval in
                    Toggle(
                        interval.displayName,
                        isOn: Binding(
                            get: { settingsVM.netSpeedUpdateInterval == interval },
                            set: {
                                if $0 {
                                    settingsVM.netSpeedUpdateInterval = interval
                                }
                            }
                        )
                    )
                    .toggleStyle(.button)
                    .controlSize(.small)
                }
            }

            Divider()

            // MARK: - Speed Unit

            SectionHeader(title: "Speed Unit")

            HStack(spacing: 4) {
                ForEach(SpeedUnit.allCases) { unit in
                    Toggle(
                        unit.rawValue,
                        isOn: Binding(
                            get: { settingsVM.speedUnit == unit },
                            set: {
                                if $0 {
                                    settingsVM.speedUnit = unit
                                }
                            }
                        )
                    )
                    .toggleStyle(.button)
                    .controlSize(.small)
                }
            }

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
                    Toggle("Start at Login", isOn: $settingsVM.autoLaunchEnabled)
                        .toggleStyle(.checkbox)
                        .fixedSize()
                        .onChange(of: settingsVM.autoLaunchEnabled, initial: false) { oldState, newState in
                            logger.info("Toggle::StartAtLogin: oldState：\(oldState), newState: \(newState)")
                        }

                    Spacer()

                    Button("Permissions") {
                        PermissionOnboardingWindowController.show(manager: permissionManager)
                    }
                    .controlSize(.small)

                    Button("Activity Monitor") {
                        onClickOpenActivityMonitor()
                    }
                    .controlSize(.small)

                    Button("Quit") {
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
        .frame(width: AppzPanelMetrics.standardPopupWidth)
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

private struct CircularColorWell: NSViewRepresentable {
    @Binding var color: Color
    var isDisabled: Bool = false

    func makeNSView(context: Context) -> NSColorWell {
        let colorWell = NSColorWell()
        colorWell.colorWellStyle = .minimal
        colorWell.translatesAutoresizingMaskIntoConstraints = false
        colorWell.wantsLayer = true
        colorWell.layer?.cornerRadius = 8
        colorWell.layer?.masksToBounds = true
        colorWell.color = NSColor(color)
        colorWell.target = context.coordinator
        colorWell.action = #selector(Coordinator.colorChanged(_:))

        NSLayoutConstraint.activate([
            colorWell.widthAnchor.constraint(equalToConstant: 16),
            colorWell.heightAnchor.constraint(equalToConstant: 16)
        ])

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
