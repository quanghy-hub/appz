import os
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

    /// - Parameters mask sampling: disabled sources keep their last published value and are not queried.
    func startPolling(
        interval: NetSpeedUpdateInterval,
        unit: SpeedUnit,
        showCPU: Bool = true,
        showRAM: Bool = true,
        showBattery: Bool = true
    ) {
        pollingTask?.cancel()
        pollingGeneration &+= 1
        let myGeneration = pollingGeneration
        pollingTask = Task { @MainActor [weak self] in
            // A (re)start must not let the first CPU reading average the whole idle gap; drop the
            // delta base so the first sample only seeds it (the published value keeps its last reading).
            if showCPU {
                await self?.systemStatsMonitor.resetCPUDeltaBase()
            }
            while !Task.isCancelled {
                guard let self, pollingGeneration == myGeneration else { return }

                let shouldContinue = await pollOnce(
                    generation: myGeneration,
                    unit: unit,
                    showCPU: showCPU,
                    showRAM: showRAM,
                    showBattery: showBattery
                )
                guard shouldContinue else { return }

                do {
                    try await Task.sleep(nanoseconds: UInt64(interval.rawValue * 1_000_000_000))
                } catch {
                    // Task was cancelled; exit loop gracefully
                    break
                }
            }
        }
    }

    private func pollOnce(
        generation: Int,
        unit: SpeedUnit,
        showCPU: Bool,
        showRAM: Bool,
        showBattery: Bool
    ) async -> Bool {
        if let primaryInterface = await networkInterfaceManager.getPrimaryInterface() {
            let speed = await netTrafficStat.getSpeed(for: primaryInterface)
            guard !Task.isCancelled, pollingGeneration == generation else { return false }
            updateNetworkSpeedText(with: speed, unit: unit)
        } else {
            guard !Task.isCancelled, pollingGeneration == generation else { return false }
            // No primary interface: show idle state instead of stale value
            menuText = SpeedFormatter.format(upload: 0, download: 0, unit: unit)
        }

        let cpu = showCPU ? await systemStatsMonitor.getCPUUsage() : nil
        let ram = showRAM ? await systemStatsMonitor.getRAMUsage() : nil
        let battery = showBattery ? await systemStatsMonitor.getBatteryInfo() : nil

        guard !Task.isCancelled, pollingGeneration == generation else { return false }

        if let cpu { cpuUsage = cpu }
        if let ram { ramUsage = ram }
        if let battery {
            batteryLevel = battery.level
            batteryIsCharging = battery.isCharging
            batteryHasBattery = battery.hasBattery
        }
        return true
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
        _cancelHandle.cancel()
    }
}

// MARK: - Helpers

/// Nonisolated cancel handle — lets deinit cancel the polling task without a MainActor hop.
///
/// `Sendable` is *checked*: the referenced `Task` lives inside an `OSAllocatedUnfairLock`, so the MainActor
/// write (`pollingTask.didSet`) and the `nonisolated deinit` read never race. Previously a plain mutable
/// property behind `@unchecked Sendable`, which was an actual data race on `deinit`.
/// Concurrently covered by the 100+ parallel set/cancel test in `SystemMonitorViewModelTests`.
final class CancelHandle: Sendable {
    private let storage = OSAllocatedUnfairLock<Task<Void, Never>?>(initialState: nil)

    var task: Task<Void, Never>? {
        get { storage.withLock { $0 } }
        set { storage.withLock { $0 = newValue } }
    }

    func cancel() {
        // Cancelling inside the critical section keeps "cancel the current task" atomic with respect to
        // a concurrent re-assignment from the MainActor.
        storage.withLock { $0?.cancel() }
    }
}
