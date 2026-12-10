import Foundation

public struct BatteryInfo: Sendable {
    public let level: Double // 0.0 - 1.0
    public let isCharging: Bool
    public let isPluggedIn: Bool
    /// True when the hardware has an internal battery. False on desktops or when no battery is detected.
    public let hasBattery: Bool

    public init(level: Double, isCharging: Bool, isPluggedIn: Bool, hasBattery: Bool = true) {
        self.level = level
        self.isCharging = isCharging
        self.isPluggedIn = isPluggedIn
        self.hasBattery = hasBattery
    }

    /// Sentinel value for hardware with no internal battery (desktop Mac).
    public static let none = BatteryInfo(level: 0.0, isCharging: false, isPluggedIn: false, hasBattery: false)
}
