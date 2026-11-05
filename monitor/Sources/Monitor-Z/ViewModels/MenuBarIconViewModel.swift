import Combine
import SwiftUI

/// ViewModel responsible for rendering the menu bar icon.
/// Subscribes to published changes from system and settings view models with debouncing
/// and signature deduplication to minimize NSImage allocations.
@MainActor
final class MenuBarIconViewModel: ObservableObject {
    @Published var currentIcon: NSImage = .init()

    private var lastIconSignature = ""
    private var pendingRefreshTask: Task<Void, Never>?
    private var cancellables = Set<AnyCancellable>()
    /// Debounce interval for icon refresh coalescing (prevents thrashing on rapid updates)
    private let debounceNanoseconds: UInt64 = 80_000_000

    let systemVM: SystemMonitorViewModel
    let settingsVM: SettingsViewModel

    init(systemVM: SystemMonitorViewModel, settingsVM: SettingsViewModel) {
        self.systemVM = systemVM
        self.settingsVM = settingsVM

        // System VM uses @Published publishers (sink ensures after didSet)
        systemVM.$menuText.sink { [weak self] _ in self?.queueRefreshIcon() }.store(in: &cancellables)
        systemVM.$cpuUsage.sink { [weak self] _ in self?.queueRefreshIcon() }.store(in: &cancellables)
        systemVM.$ramUsage.sink { [weak self] _ in self?.queueRefreshIcon() }.store(in: &cancellables)
        systemVM.$batteryLevel.sink { [weak self] _ in self?.queueRefreshIcon() }.store(in: &cancellables)
        systemVM.$batteryIsCharging.sink { [weak self] _ in self?.queueRefreshIcon() }.store(in: &cancellables)
        systemVM.$batteryHasBattery.sink { [weak self] _ in self?.queueRefreshIcon() }.store(in: &cancellables)

        // Settings VM uses @AppStorage (triggers objectWillChange); debounce ensures
        // values are read after AppStorage has committed (80ms window covers runloop)
        settingsVM.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.queueRefreshIcon() }
            .store(in: &cancellables)

        // Initial render
        refreshIcon(force: true)
    }

    func queueRefreshIcon() {
        pendingRefreshTask?.cancel()
        pendingRefreshTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                try await Task.sleep(nanoseconds: debounceNanoseconds)
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            refreshIcon()
        }
    }

    private func refreshIcon(force: Bool = false) {
        // Battery bar is only shown when hardware has a battery AND the user has enabled it
        let effectiveShowBattery = settingsVM.showBatteryBar && systemVM.batteryHasBattery

        let signature = [
            systemVM.menuText,
            String(Int(systemVM.cpuUsage * 100)),
            String(Int(systemVM.ramUsage * 100)),
            String(Int(systemVM.batteryLevel * 100)),
            String(systemVM.batteryIsCharging),
            String(systemVM.batteryHasBattery),
            String(settingsVM.showCPUBar),
            String(settingsVM.showRAMBar),
            String(effectiveShowBattery),
            settingsVM.cpuBarColor.toHex(),
            settingsVM.ramBarColor.toHex(),
            settingsVM.batteryBarColor.toHex()
        ].joined(separator: "|")

        guard force || signature != lastIconSignature else { return }
        lastIconSignature = signature

        currentIcon = MenuBarIconGenerator.generateCombinedIcon(
            text: systemVM.menuText,
            cpuUsage: systemVM.cpuUsage,
            ramUsage: systemVM.ramUsage,
            batteryLevel: systemVM.batteryLevel,
            batteryIsCharging: systemVM.batteryIsCharging,
            showCPU: settingsVM.showCPUBar,
            showRAM: settingsVM.showRAMBar,
            showBattery: effectiveShowBattery,
            cpuColor: NSColor(settingsVM.cpuBarColor),
            ramColor: NSColor(settingsVM.ramBarColor),
            batteryColor: NSColor(settingsVM.batteryBarColor)
        )
    }

    func cleanup() {
        pendingRefreshTask?.cancel()
        pendingRefreshTask = nil
        cancellables.removeAll()
    }

    deinit {
        // Best-effort cancellation; MainActor-isolated Task requires main thread
        let task = pendingRefreshTask
        if Thread.isMainThread {
            task?.cancel()
        } else {
            DispatchQueue.main.async { task?.cancel() }
        }
    }
}
