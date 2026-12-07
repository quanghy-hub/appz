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

    init() {
        Self.enforceSingleInstance()

        let container = Self.makeContainer()

        _settingsVM = StateObject(wrappedValue: container.settingsVM)
        _systemVM = StateObject(wrappedValue: container.systemVM)
        _audioMixerVM = StateObject(wrappedValue: container.audioMixerVM)
        _musicBlockerVM = StateObject(wrappedValue: container.musicBlockerVM)
        _iconVM = StateObject(wrappedValue: container.iconVM)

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
        let audioSessionCatalog = AudioSessionCatalog(processVolumeEngine: processVolumeEngine)

        let settings = SettingsViewModel(autoLaunchManager: autoLaunchManager)
        let system = SystemMonitorViewModel(
            systemStatsMonitor: systemStatsMonitor,
            netTrafficStat: netTrafficStat,
            networkInterfaceManager: networkInterfaceManager
        )
        let audioMixer = AudioMixerViewModel(audioSessionCatalog: audioSessionCatalog)
        let musicBlocker = MusicBlockerViewModel(musicBlockerService: musicBlockerService)
        let icon = MenuBarIconViewModel(systemVM: system, settingsVM: settings)

        return Container(
            settingsVM: settings,
            systemVM: system,
            audioMixerVM: audioMixer,
            musicBlockerVM: musicBlocker,
            iconVM: icon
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
    }

    var body: some Scene {
        MenuBarExtra {
            MenuContentView()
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
                .accessibilityHint("Opens the Monitor-Z menu")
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
            "upload \(upload)\(unitSuffix)",
            "download \(download)\(unitSuffix)",
            "CPU \(Int(systemVM.cpuUsage * 100)) percent",
            "RAM \(Int(systemVM.ramUsage * 100)) percent"
        ]
        if systemVM.batteryHasBattery {
            let charging = systemVM.batteryIsCharging ? " charging" : ""
            parts.append("battery \(Int(systemVM.batteryLevel * 100)) percent\(charging)")
        }
        return parts.joined(separator: ", ")
    }
}
