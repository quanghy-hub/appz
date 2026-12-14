import Combine
import SwiftUI

/// ViewModel responsible for rendering the menu bar icon.
/// Subscribes to published changes from system and settings view models with debouncing
/// and signature deduplication to minimize NSImage allocations.
@MainActor
final class MenuBarIconViewModel: ObservableObject {
    @Published var currentIcon: NSImage = .init()

    private var lastIconSignature = ""
    private var cancellables = Set<AnyCancellable>()
    /// Debounce interval for icon refresh coalescing (prevents thrashing on rapid updates)
    private let debounceNanoseconds: UInt64
    /// Injectable icon generator; defaults to MenuBarIconGenerator.generateCombinedIcon.
    private let iconGenerator: (
        _ text: String,
        _ cpuUsage: Double,
        _ ramUsage: Double,
        _ batteryLevel: Double,
        _ batteryIsCharging: Bool,
        _ showCPU: Bool,
        _ showRAM: Bool,
        _ showBattery: Bool,
        _ cpuColor: NSColor,
        _ ramColor: NSColor,
        _ batteryColor: NSColor
    ) -> NSImage

    let systemVM: SystemMonitorViewModel
    let settingsVM: SettingsViewModel

    init(
        systemVM: SystemMonitorViewModel,
        settingsVM: SettingsViewModel,
        debounceNanoseconds: UInt64 = 80_000_000,
        iconGenerator: ((
            _ text: String,
            _ cpuUsage: Double,
            _ ramUsage: Double,
            _ batteryLevel: Double,
            _ batteryIsCharging: Bool,
            _ showCPU: Bool,
            _ showRAM: Bool,
            _ showBattery: Bool,
            _ cpuColor: NSColor,
            _ ramColor: NSColor,
            _ batteryColor: NSColor
        ) -> NSImage)? = nil
    ) {
        self.debounceNanoseconds = debounceNanoseconds
        self
            .iconGenerator = iconGenerator ??
            { text, cpu, ram, battery, charging, showCPU, showRAM, showBattery, cpuColor, ramColor, batteryColor in
                MenuBarIconGenerator.generateCombinedIcon(
                    text: text,
                    cpuUsage: cpu,
                    ramUsage: ram,
                    batteryLevel: battery,
                    batteryIsCharging: charging,
                    showCPU: showCPU,
                    showRAM: showRAM,
                    showBattery: showBattery,
                    cpuColor: cpuColor,
                    ramColor: ramColor,
                    batteryColor: batteryColor
                )
            }
        self.systemVM = systemVM
        self.settingsVM = settingsVM

        // One merged pipeline: every system/settings change debounces (on the main queue, so no
        // separate receive(on:) hop) into a single refreshIcon() that re-reads committed values and
        // signature-deduplicates. Settings uses @AppStorage (objectWillChange); the debounce window
        // ensures values are read after AppStorage has committed.
        Publishers.MergeMany([
            systemVM.$menuText.dropFirst().map { _ in () }.eraseToAnyPublisher(),
            systemVM.$cpuUsage.dropFirst().map { _ in () }.eraseToAnyPublisher(),
            systemVM.$ramUsage.dropFirst().map { _ in () }.eraseToAnyPublisher(),
            systemVM.$batteryLevel.dropFirst().map { _ in () }.eraseToAnyPublisher(),
            systemVM.$batteryIsCharging.dropFirst().map { _ in () }.eraseToAnyPublisher(),
            systemVM.$batteryHasBattery.dropFirst().map { _ in () }.eraseToAnyPublisher(),
            settingsVM.objectWillChange.map { _ in () }.eraseToAnyPublisher()
        ])
        .debounce(for: .nanoseconds(Int(debounceNanoseconds)), scheduler: DispatchQueue.main)
        .sink { [weak self] _ in self?.refreshIcon() }
        .store(in: &cancellables)

        // Initial render
        refreshIcon(force: true)
    }

    private func refreshIcon(force: Bool = false) {
        // Battery bar is only shown when hardware has a battery AND the user has enabled it
        let effectiveShowBattery = settingsVM.showBatteryBar && systemVM.batteryHasBattery

        // Effective appearance is part of the signature: the generator bakes dark/light colors
        // into a non-template image, so a light/dark flip must re-render even at identical values.
        let appearanceName = NSApp?.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua])?.rawValue ?? "unknown"
        let signature = [
            appearanceName,
            systemVM.menuText,
            String(Int(systemVM.cpuUsage * 100)),
            String(Int(systemVM.ramUsage * 100)),
            String(Int(systemVM.batteryLevel * 100)),
            String(systemVM.batteryIsCharging),
            String(systemVM.batteryHasBattery),
            String(settingsVM.showCPUBar),
            String(settingsVM.showRAMBar),
            String(effectiveShowBattery),
            settingsVM.speedUnit.rawValue,
            settingsVM.cpuBarColor.toHex(),
            settingsVM.ramBarColor.toHex(),
            settingsVM.batteryBarColor.toHex()
        ].joined(separator: "|")

        guard force || signature != lastIconSignature else { return }
        lastIconSignature = signature

        currentIcon = iconGenerator(
            menuBarDisplayText(systemVM.menuText),
            systemVM.cpuUsage,
            systemVM.ramUsage,
            systemVM.batteryLevel,
            systemVM.batteryIsCharging,
            settingsVM.showCPUBar,
            settingsVM.showRAMBar,
            effectiveShowBattery,
            NSColor(settingsVM.cpuBarColor),
            NSColor(settingsVM.ramBarColor),
            NSColor(settingsVM.batteryBarColor)
        )
    }

    /// The menu bar shows numbers only (no arrows, no unit); auto mode embeds its
    /// unit letter in `SpeedFormatter.format`, so it is stripped here because
    /// that formatter's exact output is covered by tests.
    private func menuBarDisplayText(_ text: String) -> String {
        text
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { line in
                guard settingsVM.speedUnit == .auto, let last = line.last, last.isLetter else {
                    return String(line)
                }
                return String(line.dropLast())
            }
            .joined(separator: "\n")
    }
}
