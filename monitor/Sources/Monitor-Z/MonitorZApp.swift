import AppzFoundation
import SwiftUI

/// Composition root for Monitor-Z.
/// Handles single-instance guard and dependency wiring via factory methods for testability.
@main
struct MonitorZApp: App {
    @StateObject private var settingsVM: SettingsViewModel
    @StateObject private var systemVM: SystemMonitorViewModel
    @StateObject private var audioMixerVM: AudioMixerViewModel
    @StateObject private var musicBlockerVM: MusicBlockerViewModel
    @StateObject private var iconVM: MenuBarIconViewModel
    @StateObject private var permissionManager: PermissionManager

    init() {
        Self.enforceSingleInstance()

        let container = Self.makeContainer()

        _settingsVM = StateObject(wrappedValue: container.settingsVM)
        _systemVM = StateObject(wrappedValue: container.systemVM)
        _audioMixerVM = StateObject(wrappedValue: container.audioMixerVM)
        _musicBlockerVM = StateObject(wrappedValue: container.musicBlockerVM)
        _iconVM = StateObject(wrappedValue: container.iconVM)
        _permissionManager = StateObject(wrappedValue: container.permissionManager)

        // Start polling after all VMs are initialized
        container.systemVM.startPolling(
            interval: container.settingsVM.netSpeedUpdateInterval,
            unit: container.settingsVM.speedUnit
        )
    }

    /// Factory for dependency container; extracted for testability and SRP.
    private static func makeContainer() -> Container {
        let autoLaunchManager = AutoLaunchManager()
        let networkInterfaceManager = NetworkInterfaceManager()
        let musicBlockerService = MusicBlockerService()
        let systemStatsMonitor = SystemStatsMonitor()
        let netTrafficStat = NetTrafficStatReceiver()
        let processVolumeEngine = ProcessVolumeEngine.shared
        let permissionManager = PermissionManager()
        let audioSessionCatalog = AudioSessionCatalog(processVolumeEngine: processVolumeEngine)

        let settings = SettingsViewModel(autoLaunchManager: autoLaunchManager)
        let system = SystemMonitorViewModel(
            systemStatsMonitor: systemStatsMonitor,
            netTrafficStat: netTrafficStat,
            networkInterfaceManager: networkInterfaceManager
        )
        let audioMixer = AudioMixerViewModel(audioSessionCatalog: audioSessionCatalog)
        let musicBlocker = MusicBlockerViewModel(
            musicBlockerService: musicBlockerService,
            permissionManager: permissionManager
        )
        let icon = MenuBarIconViewModel(systemVM: system, settingsVM: settings)

        return Container(
            settingsVM: settings,
            systemVM: system,
            audioMixerVM: audioMixer,
            musicBlockerVM: musicBlocker,
            iconVM: icon,
            permissionManager: permissionManager
        )
    }

    private static func enforceSingleInstance() {
        if !AppInstanceGuard.shouldContinueLaunching() {
            NSApplication.shared.terminate(nil)
        }
    }

    private struct Container {
        let settingsVM: SettingsViewModel
        let systemVM: SystemMonitorViewModel
        let audioMixerVM: AudioMixerViewModel
        let musicBlockerVM: MusicBlockerViewModel
        let iconVM: MenuBarIconViewModel
        let permissionManager: PermissionManager
    }

    var body: some Scene {
        MenuBarExtra {
            MenuContentView(permissionManager: permissionManager)
                .environmentObject(settingsVM)
                .environmentObject(systemVM)
                .environmentObject(audioMixerVM)
                .environmentObject(musicBlockerVM)
                .onChange(of: PollingSettings(
                    interval: settingsVM.netSpeedUpdateInterval,
                    unit: settingsVM.speedUnit
                )) { _, newValue in
                    // G4: coalesced from two onChange handlers so polling restarts at most once per SwiftUI pass
                    systemVM.startPolling(interval: newValue.interval, unit: newValue.unit)
                }
        } label: {
            Image(nsImage: iconVM.currentIcon)
                .tag("MenuBarIcon")
                .accessibilityLabel(menuBarAccessibilityLabel)
                .accessibilityHint("Mở menu Monitor-Z")
        }
        .menuBarExtraStyle(.window)
    }

    /// VoiceOver summary of the template icon: speeds, CPU, RAM and battery when the hardware has one.
    private var menuBarAccessibilityLabel: String {
        let lines = systemVM.menuText.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        let upload = lines.first ?? "0"
        let download = lines.count > 1 ? lines[1] : "0"
        let unitSuffix = settingsVM.speedUnit.menuBarSuffix

        var parts = [
            "Monitor-Z",
            "tải lên \(upload)\(unitSuffix)",
            "tải xuống \(download)\(unitSuffix)",
            "CPU \(Int(systemVM.cpuUsage * 100)) phần trăm",
            "RAM \(Int(systemVM.ramUsage * 100)) phần trăm"
        ]
        if systemVM.batteryHasBattery {
            let charging = systemVM.batteryIsCharging ? " đang sạc" : ""
            parts.append("pin \(Int(systemVM.batteryLevel * 100)) phần trăm\(charging)")
        }
        return parts.joined(separator: ", ")
    }
}
