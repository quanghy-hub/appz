/// Small Equatable struct used by MonitorZApp to coalesce onChange handlers for polling (G4).
struct PollingSettings: Equatable {
    let interval: NetSpeedUpdateInterval
    let unit: SpeedUnit
}
