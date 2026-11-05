import Foundation

struct BatteryInfo {
    let level: Double // 0.0 - 1.0
    let isCharging: Bool
    let isPluggedIn: Bool
    /// True when the hardware has an internal battery. False on desktops or when no battery is detected.
    let hasBattery: Bool

    init(level: Double, isCharging: Bool, isPluggedIn: Bool, hasBattery: Bool = true) {
        self.level = level
        self.isCharging = isCharging
        self.isPluggedIn = isPluggedIn
        self.hasBattery = hasBattery
    }

    /// Sentinel value for hardware with no internal battery (desktop Mac).
    static let none = BatteryInfo(level: 0.0, isCharging: false, isPluggedIn: false, hasBattery: false)
}
