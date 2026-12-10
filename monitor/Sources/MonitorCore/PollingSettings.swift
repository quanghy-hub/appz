import Foundation

/// Small Equatable struct used by MonitorZApp to coalesce onChange handlers for polling (G4).
public struct PollingSettings: Equatable, Sendable {
    public let interval: NetSpeedUpdateInterval
    public let unit: SpeedUnit
    public init(interval: NetSpeedUpdateInterval, unit: SpeedUnit) {
        self.interval = interval
        self.unit = unit
    }
}
