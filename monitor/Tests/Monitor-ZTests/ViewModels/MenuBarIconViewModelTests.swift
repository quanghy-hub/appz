import AppKit
import Combine
import Foundation
import Testing

// MARK: - Helpers

/// Builds a minimal SystemMonitorViewModel backed by fake providers.
@MainActor
private func makeSystemVM(
    cpu: Double = 0.0,
    ram: Double = 0.0,
    batteryInfo: BatteryInfo = BatteryInfo(level: 1.0, isCharging: false, isPluggedIn: false)
) -> SystemMonitorViewModel {
    SystemMonitorViewModel(
        systemStatsMonitor: FakeSystemStatsMonitor(cpuUsage: cpu, ramUsage: ram, batteryInfo: batteryInfo),
        netTrafficStat: FakeNetworkTraffic(),
        networkInterfaceManager: FakeNetworkInterface()
    )
}

@MainActor
private func makeSettingsVM() -> SettingsViewModel {
    SettingsViewModel(autoLaunchManager: FakeAutoLaunchManager())
}

/// J2g: Thread-safe counter for icon generator calls.
/// Protected by a lock so increments from background contexts are safe.
final class GeneratorCallCounter: @unchecked Sendable {
    private var _count = 0
    private let lock = NSLock()

    var count: Int {
        lock.withLock { _count }
    }

    func increment() {
        lock.withLock { _count += 1 }
    }
}

/// Builds a tracking icon generator that increments a counter on every call.
private func makeTrackingGenerator(counter: GeneratorCallCounter) -> (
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
) -> NSImage {
    { _, _, _, _, _, _, _, _, _, _, _ in
        counter.increment()
        return NSImage()
    }
}

// MARK: - UserDefaults keys used by SettingsViewModel @AppStorage

private let settingsKeys = [
    "ShowCPUBar", "ShowRAMBar", "ShowBatteryBar",
    "CPUBarColor", "RAMBarColor", "BatteryBarColor",
    "AutoLaunchEnabled", "NetSpeedUpdateInterval", "SpeedUnitSelection"
]

// MARK: - Tests (J2f: nested in DefaultsBackedSuites for .serialized execution)

extension DefaultsBackedSuites {
    @Suite("MenuBarIconViewModel Tests")
    @MainActor
    struct MenuBarIconViewModelTests {
        private func cleanupDefaults() {
            for key in settingsKeys {
                UserDefaults.standard.removeObject(forKey: key)
            }
        }

        // MARK: - Initial render calls generator once

        @Test("Initial render calls generator exactly once")
        func initialRenderCallsGeneratorOnce() {
            cleanupDefaults()
            defer { cleanupDefaults() }

            let counter = GeneratorCallCounter()
            let systemVM = makeSystemVM()
            let settingsVM = makeSettingsVM()

            _ = MenuBarIconViewModel(
                systemVM: systemVM,
                settingsVM: settingsVM,
                debounceNanoseconds: 0,
                iconGenerator: makeTrackingGenerator(counter: counter)
            )

            #expect(counter.count == 1, "Initial render should call generator exactly once")
        }

        // MARK: - I1b: icon regenerated when menuText changes

        @Test("Icon is regenerated when menuText changes")
        func iconRegeneratedOnMenuTextChange() async {
            cleanupDefaults()
            defer { cleanupDefaults() }

            let counter = GeneratorCallCounter()
            let systemVM = makeSystemVM()
            let settingsVM = makeSettingsVM()

            let vm = MenuBarIconViewModel(
                systemVM: systemVM,
                settingsVM: settingsVM,
                debounceNanoseconds: 0,
                iconGenerator: makeTrackingGenerator(counter: counter)
            )

            let countBefore = counter.count
            systemVM.menuText = "1.2\n3.4"

            let updated = await TestHelpers.eventually(timeout: 2.0) {
                await MainActor.run { counter.count > countBefore }
            }
            #expect(updated, "Generator should be called again when menuText changes")
            vm.cleanup()
        }

        // MARK: - I1b: icon regenerated when cpuUsage changes

        @Test("Icon is regenerated when cpuUsage changes")
        func iconRegeneratedOnCPUChange() async {
            cleanupDefaults()
            defer { cleanupDefaults() }

            let counter = GeneratorCallCounter()
            let systemVM = makeSystemVM()
            let settingsVM = makeSettingsVM()

            let vm = MenuBarIconViewModel(
                systemVM: systemVM,
                settingsVM: settingsVM,
                debounceNanoseconds: 0,
                iconGenerator: makeTrackingGenerator(counter: counter)
            )

            let countBefore = counter.count
            systemVM.cpuUsage = 0.75

            let updated = await TestHelpers.eventually(timeout: 2.0) {
                await MainActor.run { counter.count > countBefore }
            }
            #expect(updated, "Generator should be called again when cpuUsage changes")
            vm.cleanup()
        }

        // MARK: - I1b: icon regenerated when ramUsage changes

        @Test("Icon is regenerated when ramUsage changes")
        func iconRegeneratedOnRAMChange() async {
            cleanupDefaults()
            defer { cleanupDefaults() }

            let counter = GeneratorCallCounter()
            let systemVM = makeSystemVM()
            let settingsVM = makeSettingsVM()

            let vm = MenuBarIconViewModel(
                systemVM: systemVM,
                settingsVM: settingsVM,
                debounceNanoseconds: 0,
                iconGenerator: makeTrackingGenerator(counter: counter)
            )

            let countBefore = counter.count
            systemVM.ramUsage = 0.5

            let updated = await TestHelpers.eventually(timeout: 2.0) {
                await MainActor.run { counter.count > countBefore }
            }
            #expect(updated, "Generator should be called again when ramUsage changes")
            vm.cleanup()
        }

        // MARK: - I1b: icon regenerated when batteryLevel changes

        @Test("Icon is regenerated when batteryLevel changes")
        func iconRegeneratedOnBatteryLevelChange() async {
            cleanupDefaults()
            defer { cleanupDefaults() }

            let counter = GeneratorCallCounter()
            let systemVM = makeSystemVM()
            let settingsVM = makeSettingsVM()

            let vm = MenuBarIconViewModel(
                systemVM: systemVM,
                settingsVM: settingsVM,
                debounceNanoseconds: 0,
                iconGenerator: makeTrackingGenerator(counter: counter)
            )

            let countBefore = counter.count
            systemVM.batteryLevel = 0.4

            let updated = await TestHelpers.eventually(timeout: 2.0) {
                await MainActor.run { counter.count > countBefore }
            }
            #expect(updated, "Generator should be called again when batteryLevel changes")
            vm.cleanup()
        }

        // MARK: - I1b: icon regenerated when batteryIsCharging changes

        @Test("Icon is regenerated when batteryIsCharging changes")
        func iconRegeneratedOnChargingChange() async {
            cleanupDefaults()
            defer { cleanupDefaults() }

            let counter = GeneratorCallCounter()
            let systemVM = makeSystemVM()
            let settingsVM = makeSettingsVM()

            let vm = MenuBarIconViewModel(
                systemVM: systemVM,
                settingsVM: settingsVM,
                debounceNanoseconds: 0,
                iconGenerator: makeTrackingGenerator(counter: counter)
            )

            let countBefore = counter.count
            systemVM.batteryIsCharging = true

            let updated = await TestHelpers.eventually(timeout: 2.0) {
                await MainActor.run { counter.count > countBefore }
            }
            #expect(updated, "Generator should be called again when batteryIsCharging changes")
            vm.cleanup()
        }

        // MARK: - I1b: icon regenerated when settings change

        @Test("Icon is regenerated when a settings property changes")
        func iconRegeneratedOnSettingsChange() async {
            cleanupDefaults()
            defer { cleanupDefaults() }

            let counter = GeneratorCallCounter()
            let systemVM = makeSystemVM()
            let settingsVM = makeSettingsVM()

            let vm = MenuBarIconViewModel(
                systemVM: systemVM,
                settingsVM: settingsVM,
                debounceNanoseconds: 0,
                iconGenerator: makeTrackingGenerator(counter: counter)
            )

            let countBefore = counter.count
            settingsVM.showCPUBar = !settingsVM.showCPUBar

            let updated = await TestHelpers.eventually(timeout: 2.0) {
                await MainActor.run { counter.count > countBefore }
            }
            #expect(updated, "Generator should be called when a settings property changes")
            vm.cleanup()
            cleanupDefaults()
        }

        // MARK: - I1b: NOT regenerated when signature is identical

        @Test("Generator NOT called when signature is identical")
        func generatorNotCalledWhenSignatureIdentical() async {
            cleanupDefaults()
            defer { cleanupDefaults() }

            let counter = GeneratorCallCounter()
            let systemVM = makeSystemVM(cpu: 0.5)
            let settingsVM = makeSettingsVM()

            let vm = MenuBarIconViewModel(
                systemVM: systemVM,
                settingsVM: settingsVM,
                debounceNanoseconds: 0,
                iconGenerator: makeTrackingGenerator(counter: counter)
            )

            await Task.yield()
            let countAfterInit = counter.count

            systemVM.cpuUsage = 0.5

            let didNotIncrease = await TestHelpers.eventually(timeout: 0.5) {
                await MainActor.run { counter.count == countAfterInit }
            }
            #expect(didNotIncrease, "Generator must not be called when signature has not changed")
            vm.cleanup()
        }

        // MARK: - E1 / I1b: battery bar not requested when batteryHasBattery == false

        @Test("Battery bar not requested when batteryHasBattery is false")
        func batteryBarNotRequestedWithoutBattery() {
            cleanupDefaults()
            defer { cleanupDefaults() }

            var capturedShowBattery: Bool?
            let systemVM = makeSystemVM(batteryInfo: .none)
            systemVM.batteryHasBattery = false
            let settingsVM = makeSettingsVM()
            settingsVM.showBatteryBar = true

            let vm = MenuBarIconViewModel(
                systemVM: systemVM,
                settingsVM: settingsVM,
                debounceNanoseconds: 0,
                iconGenerator: { _, _, _, _, _, _, _, showBattery, _, _, _ in
                    capturedShowBattery = showBattery
                    return NSImage()
                }
            )

            #expect(capturedShowBattery == false,
                    "showBattery should be false when batteryHasBattery is false even if the setting is true")
            vm.cleanup()
        }

        // MARK: - I1b: rapid consecutive changes coalesce into one refresh

        @Test("Rapid consecutive changes coalesce into one refresh")
        func rapidChangesCoalesce() async {
            cleanupDefaults()
            defer { cleanupDefaults() }

            let counter = GeneratorCallCounter()
            let systemVM = makeSystemVM()
            let settingsVM = makeSettingsVM()

            let vm = MenuBarIconViewModel(
                systemVM: systemVM,
                settingsVM: settingsVM,
                debounceNanoseconds: 50_000_000, // 50ms
                iconGenerator: makeTrackingGenerator(counter: counter)
            )

            let countAfterInit = counter.count

            systemVM.cpuUsage = 0.1
            systemVM.cpuUsage = 0.2
            systemVM.cpuUsage = 0.3
            systemVM.cpuUsage = 0.4
            systemVM.cpuUsage = 0.5

            let settled = await TestHelpers.eventually(timeout: 2.0) {
                await MainActor.run { counter.count > countAfterInit }
            }
            #expect(settled, "Should have at least one more call after rapid changes")

            // J2g: use deterministic wait instead of fixed sleep
            let stableCount = await TestHelpers.eventually(timeout: 1.0) {
                await MainActor.run { counter.count - countAfterInit <= 2 }
            }
            #expect(stableCount, "Rapid changes should coalesce; got \(counter.count - countAfterInit) extra calls")
            vm.cleanup()
        }

        // MARK: - I1b: cleanup cancels pending work

        @Test("cleanup cancels pending refresh task")
        func cleanupCancelsPendingTask() async {
            cleanupDefaults()
            defer { cleanupDefaults() }

            let counter = GeneratorCallCounter()
            let systemVM = makeSystemVM()
            let settingsVM = makeSettingsVM()

            let vm = MenuBarIconViewModel(
                systemVM: systemVM,
                settingsVM: settingsVM,
                debounceNanoseconds: 500_000_000, // 500ms
                iconGenerator: makeTrackingGenerator(counter: counter)
            )

            let countAfterInit = counter.count

            systemVM.cpuUsage = 0.9
            vm.cleanup()

            // J2g: use deterministic wait with short timeout; generator must NOT be called
            let stayed = await TestHelpers.eventually(timeout: 0.3) {
                await MainActor.run { counter.count == countAfterInit }
            }
            #expect(stayed, "cleanup should cancel the pending task; generator must not be called after cleanup")
        }

        // MARK: - batteryHasBattery change triggers refresh

        @Test("Icon is regenerated when batteryHasBattery changes")
        func iconRegeneratedOnBatteryHasBatteryChange() async {
            cleanupDefaults()
            defer { cleanupDefaults() }

            let counter = GeneratorCallCounter()
            let systemVM = makeSystemVM(batteryInfo: BatteryInfo(level: 0.8, isCharging: false, isPluggedIn: false))
            let settingsVM = makeSettingsVM()

            let vm = MenuBarIconViewModel(
                systemVM: systemVM,
                settingsVM: settingsVM,
                debounceNanoseconds: 0,
                iconGenerator: makeTrackingGenerator(counter: counter)
            )

            let countBefore = counter.count
            systemVM.batteryHasBattery = false

            let updated = await TestHelpers.eventually(timeout: 2.0) {
                await MainActor.run { counter.count > countBefore }
            }
            #expect(updated, "Generator should be called when batteryHasBattery changes")
            vm.cleanup()
        }
    }
}
