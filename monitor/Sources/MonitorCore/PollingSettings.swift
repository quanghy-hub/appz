import Foundation

/// Small Equatable struct used by MonitorZApp to coalesce onChange handlers for polling (G4).
public struct PollingSettings: Equatable, Sendable {
    public let interval: NetSpeedUpdateInterval
    public let unit: SpeedUnit
    public let showCPU: Bool
    public let showRAM: Bool
    public let showBattery: Bool
    public init(
        interval: NetSpeedUpdateInterval,
        unit: SpeedUnit,
        showCPU: Bool = true,
        showRAM: Bool = true,
        showBattery: Bool = true
    ) {
        self.interval = interval
        self.unit = unit
        self.showCPU = showCPU
        self.showRAM = showRAM
        self.showBattery = showBattery
    }
}
