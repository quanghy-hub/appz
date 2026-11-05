import SwiftUI

@MainActor
final class SystemMonitorViewModel: ObservableObject {
    @Published var menuText = "0.0\n0.0"
    @Published var cpuUsage: Double = 0.0
    @Published var ramUsage: Double = 0.0
    @Published var batteryLevel: Double = 1.0
    @Published var batteryIsCharging: Bool = false
    /// False on hardware without an internal battery (desktop Mac).
    @Published var batteryHasBattery: Bool = true

    let systemStatsMonitor: any SystemStatsProviding
    let netTrafficStat: any NetworkTrafficProviding
    let networkInterfaceManager: any NetworkInterfaceProviding

    // Nonisolated cancel handle so deinit can cancel without a MainActor hop.
    private nonisolated let _cancelHandle = CancelHandle()
    private var pollingGeneration: Int = 0
    private var pollingTask: Task<Void, Never>? {
        didSet { _cancelHandle.task = pollingTask }
    }

    init(
        systemStatsMonitor: any SystemStatsProviding,
        netTrafficStat: any NetworkTrafficProviding,
        networkInterfaceManager: any NetworkInterfaceProviding
    ) {
        self.systemStatsMonitor = systemStatsMonitor
        self.netTrafficStat = netTrafficStat
        self.networkInterfaceManager = networkInterfaceManager
    }

    func startPolling(interval: NetSpeedUpdateInterval, unit: SpeedUnit) {
        pollingTask?.cancel()
        pollingGeneration &+= 1
        let myGeneration = pollingGeneration
        pollingTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let self, pollingGeneration == myGeneration else { return }

                if let primaryInterface = await networkInterfaceManager.getPrimaryInterface() {
                    let speed = await netTrafficStat.getSpeed(for: primaryInterface)
                    guard !Task.isCancelled, pollingGeneration == myGeneration else { return }
                    updateNetworkSpeedText(with: speed, unit: unit)
                } else {
                    guard !Task.isCancelled, pollingGeneration == myGeneration else { return }
                    // No primary interface: show idle state instead of stale value
                    menuText = SpeedFormatter.format(upload: 0, download: 0, unit: unit)
                }

                let cpu = await systemStatsMonitor.getCPUUsage()
                let ram = await systemStatsMonitor.getRAMUsage()
                let battery = await systemStatsMonitor.getBatteryInfo()

                guard !Task.isCancelled, pollingGeneration == myGeneration else { return }

                cpuUsage = cpu
                ramUsage = ram
                batteryLevel = battery.level
                batteryIsCharging = battery.isCharging
                batteryHasBattery = battery.hasBattery

                do {
                    try await Task.sleep(nanoseconds: UInt64(interval.rawValue * 1_000_000_000))
                } catch {
                    // Task was cancelled; exit loop gracefully
                    break
                }
            }
        }
    }

    func stopPolling() {
        pollingTask?.cancel()
        pollingTask = nil
        pollingGeneration &+= 1
    }

    private func updateNetworkSpeedText(with speed: (upload: Double, download: Double)?, unit: SpeedUnit) {
        guard let speed else {
            menuText = SpeedFormatter.format(upload: 0, download: 0, unit: unit)
            return
        }
        menuText = SpeedFormatter.format(upload: speed.upload, download: speed.download, unit: unit)
    }

    nonisolated deinit {
        _cancelHandle.task?.cancel()
    }
}

// MARK: - Helpers

/// Nonisolated cancel handle — lets deinit cancel the polling task without a MainActor hop.
private final class CancelHandle: @unchecked Sendable {
    var task: Task<Void, Never>?
}
