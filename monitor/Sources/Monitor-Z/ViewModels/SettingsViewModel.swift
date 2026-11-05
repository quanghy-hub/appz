import SwiftUI

@MainActor
final class SettingsViewModel: ObservableObject {
    @AppStorage("AutoLaunchEnabled") var autoLaunchEnabled: Bool = false {
        didSet {
            guard !_isRevertingAutoLaunch else { return }
            do {
                try autoLaunchManager.setEnabled(autoLaunchEnabled)
                // Clear any previous error on success
                autoLaunchError = nil
            } catch {
                logger.warning("SettingsViewModel: autoLaunch toggle failed - \(error.localizedDescription)")
                // Surface the error and revert the toggle without re-entering didSet
                autoLaunchError = error.localizedDescription
                _isRevertingAutoLaunch = true
                autoLaunchEnabled = !autoLaunchEnabled
                _isRevertingAutoLaunch = false
            }
        }
    }

    /// Re-entry guard: prevents the revert assignment from recursing into didSet.
    private var _isRevertingAutoLaunch = false

    /// Non-nil when the last start-at-login toggle failed; cleared on next success.
    @Published var autoLaunchError: String?

    @AppStorage("NetSpeedUpdateInterval") var netSpeedUpdateInterval: NetSpeedUpdateInterval = .twoSeconds
    @AppStorage("SpeedUnitSelection") var speedUnit: SpeedUnit = .auto

    @AppStorage("ShowCPUBar") var showCPUBar: Bool = true
    @AppStorage("ShowRAMBar") var showRAMBar: Bool = true
    @AppStorage("ShowBatteryBar") var showBatteryBar: Bool = true

    @AppStorage("CPUBarColor") var cpuBarColor: Color = .init(hex: "#34C759")
    @AppStorage("RAMBarColor") var ramBarColor: Color = .init(hex: "#007AFF")
    @AppStorage("BatteryBarColor") var batteryBarColor: Color = .init(hex: "#34C759")

    let autoLaunchManager: any AutoLaunchManaging

    init(autoLaunchManager: any AutoLaunchManaging = AutoLaunchManager()) {
        self.autoLaunchManager = autoLaunchManager

        // Sync initial state: SMAppService status is synchronously readable via
        // LaunchAtLoginManager.isAppServiceEnabled, so we read it directly without deferring.
        // We still must defer one runloop tick because @AppStorage reads its persisted value
        // during the first didSet after init and we must not trigger the didSet error-revert
        // path during initialisation. Task { } is the correct deferral here.
        Task { @MainActor [weak self] in
            guard let self else { return }
            let actual = self.autoLaunchManager.isEnabled
            if autoLaunchEnabled != actual {
                // Directly update the AppStorage key without triggering didSet side-effects.
                // We use UserDefaults to avoid an extra SMAppService call during sync.
                UserDefaults.standard.set(actual, forKey: "AutoLaunchEnabled")
            }
        }
    }
}
