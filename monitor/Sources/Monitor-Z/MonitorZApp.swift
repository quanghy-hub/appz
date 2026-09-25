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
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil ||
            ProcessInfo.processInfo.environment["XCTestBundlePath"] != nil ||
            NSClassFromString("XCTestCase") != nil
        {
            return
        }

        if NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "")
            .count > 1
        {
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
                .onChange(of: settingsVM.netSpeedUpdateInterval) { _, newValue in
                    systemVM.startPolling(interval: newValue, unit: settingsVM.speedUnit)
                }
                .onChange(of: settingsVM.speedUnit) { _, newValue in
                    systemVM.startPolling(interval: settingsVM.netSpeedUpdateInterval, unit: newValue)
                }
        } label: {
            Image(nsImage: iconVM.currentIcon)
                .tag("MenuBarIcon")
        }
        .menuBarExtraStyle(.window)
    }
}
