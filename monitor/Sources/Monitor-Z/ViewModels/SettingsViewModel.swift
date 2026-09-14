import SwiftUI

@MainActor
final class SettingsViewModel: ObservableObject {
    @AppStorage("AutoLaunchEnabled") var autoLaunchEnabled: Bool = false {
        didSet {
            // Use throwing setter for proper error surfacing; fallback to legacy setter
            do {
                try autoLaunchManager.setEnabled(autoLaunchEnabled)
            } catch {
                logger.warning("SettingsViewModel: autoLaunch toggle failed - \(error.localizedDescription)")
            }
        }
    }

    @AppStorage("NetSpeedUpdateInterval") var netSpeedUpdateInterval: NetSpeedUpdateInterval = .twoSeconds
    @AppStorage("SpeedUnitSelection") var speedUnit: SpeedUnit = .auto

    @AppStorage("ShowCPUBar") var showCPUBar: Bool = true
    @AppStorage("ShowRAMBar") var showRAMBar: Bool = true
    @AppStorage("ShowBatteryBar") var showBatteryBar: Bool = true

    @AppStorage("CPUBarColor") var cpuBarColor: Color = .init(hex: "#34C759")
    @AppStorage("RAMBarColor") var ramBarColor: Color = .init(hex: "#007AFF")
    @AppStorage("BatteryBarColor") var batteryBarColor: Color = .init(hex: "#34C759")

    let autoLaunchManager: AutoLaunchManager

    init(autoLaunchManager: AutoLaunchManager) {
        self.autoLaunchManager = autoLaunchManager

        // Sync initial state on next runloop without redundant DispatchQueue hop
        // (already on MainActor, use Task to defer until after @AppStorage loads)
        Task { @MainActor [weak self] in
            guard let self else { return }
            // Only overwrite if mismatch to avoid flicker
            let actual = self.autoLaunchManager.isEnabled
            if self.autoLaunchEnabled != actual {
                self.autoLaunchEnabled = actual
            }
        }
    }
}
