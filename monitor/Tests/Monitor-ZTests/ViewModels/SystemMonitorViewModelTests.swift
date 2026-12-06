import Combine
import Foundation
import Testing

/// Mock implementations for ViewModel testing
actor MockSystemStatsMonitor: SystemStatsProviding {
    var cpuUsage: Double
    var ramUsage: Double
    var batteryInfo: BatteryInfo
    private(set) var callCount = 0

    init(
        cpuUsage: Double = 0.5,
        ramUsage: Double = 0.6,
        batteryInfo: BatteryInfo = BatteryInfo(level: 0.8, isCharging: true, isPluggedIn: true)
    ) {
        self.cpuUsage = cpuUsage
        self.ramUsage = ramUsage
        self.batteryInfo = batteryInfo
    }

    func getCPUUsage() async -> Double {
        callCount += 1
        return cpuUsage
    }

    func getRAMUsage() async -> Double {
        ramUsage
    }

    func getBatteryInfo() async -> BatteryInfo {
        batteryInfo
    }
}

actor MockNetworkTraffic: NetworkTrafficProviding {
    var speed: (upload: Double, download: Double)? = (upload: 1000, download: 2000)
    func getSpeed(for _: String) async -> (upload: Double, download: Double)? {
        speed
    }

    func reset() async {
        speed = nil
    }
}

actor MockNetworkInterface: NetworkInterfaceProviding {
    var primaryInterface: String?

    init(primaryInterface: String? = "en0") {
        self.primaryInterface = primaryInterface
    }

    func getPrimaryInterface() async -> String? {
        primaryInterface
    }
}

/// Stats double whose CPU calls can be held in flight one by one, so a test can prove that a stale
/// polling generation never publishes. Call 1 returns `staleCPU`, later calls return `freshCPU`.
actor GatedSystemStatsMonitor: SystemStatsProviding {
    private let staleCPU: Double
    private let freshCPU: Double
    private(set) var cpuCallCount = 0
    private(set) var ramCallCount = 0
    private(set) var batteryCallCount = 0
    /// Waiters per CPU call index (0 = first call, 1 = every later call).
    private var waiters: [[CheckedContinuation<Void, Never>]] = [[], []]
    private var released: [Bool] = [false, false]

    init(staleCPU: Double, freshCPU: Double) {
        self.staleCPU = staleCPU
        self.freshCPU = freshCPU
    }

    func getCPUUsage() async -> Double {
        cpuCallCount += 1
        let index = min(cpuCallCount, 2) - 1
        if !released[index] {
            await withCheckedContinuation { waiters[index].append($0) }
        }
        return index == 0 ? staleCPU : freshCPU
    }

    func getRAMUsage() async -> Double {
        ramCallCount += 1
        return 0.3
    }

    func getBatteryInfo() async -> BatteryInfo {
        batteryCallCount += 1
        return BatteryInfo(level: 0.5, isCharging: false, isPluggedIn: false)
    }

    /// Releases the CPU call at `index` (0 = first, 1 = second and later) and all waiters queued behind it.
    func releaseCPUCall(_ index: Int) {
        guard index >= 0, index < released.count else { return }
        released[index] = true
        let pending = waiters[index]
        waiters[index] = []
        for waiter in pending {
            waiter.resume()
        }
    }
}

/// Records every value published by a `@Published` property (thread-safe: Combine may deliver anywhere).
final class ValueRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var _values: [Double] = []

    var values: [Double] {
        lock.withLock { _values }
    }

    func record(_ value: Double) {
        lock.withLock { _values.append(value) }
    }
}

@Suite("SystemMonitorViewModel Tests")
@MainActor
struct SystemMonitorViewModelTests {
    @Test("Initial state")
    func initialState() {
        let vm = SystemMonitorViewModel(
            systemStatsMonitor: MockSystemStatsMonitor(),
            netTrafficStat: MockNetworkTraffic(),
            networkInterfaceManager: MockNetworkInterface()
        )
        #expect(vm.menuText == "0.0\n0.0")
        #expect(vm.cpuUsage == 0.0)
        #expect(vm.ramUsage == 0.0)
    }

    @Test("Polling updates stats")
    func pollingUpdates() async {
        let stats = MockSystemStatsMonitor(cpuUsage: 0.75, ramUsage: 0.4)
        let vm = SystemMonitorViewModel(
            systemStatsMonitor: stats,
            netTrafficStat: MockNetworkTraffic(),
            networkInterfaceManager: MockNetworkInterface()
        )
        vm.startPolling(interval: .oneSecond, unit: .bytes)
        // Wait until at least one poll cycle has run (cpu updated from 0.0 → 0.75)
        await TestHelpers.eventually(timeout: 3.0) {
            await MainActor.run { vm.cpuUsage == 0.75 }
        }
        #expect(vm.cpuUsage == 0.75)
        #expect(vm.ramUsage == 0.4)
        vm.stopPolling()
    }

    @Test("Nil interface shows idle text and polling actually ran")
    func nilInterfaceIdleWithCallCount() async {
        let iface = MockNetworkInterface(primaryInterface: nil)
        let stats = MockSystemStatsMonitor()
        let vm = SystemMonitorViewModel(
            systemStatsMonitor: stats,
            netTrafficStat: MockNetworkTraffic(),
            networkInterfaceManager: iface
        )
        vm.startPolling(interval: .oneSecond, unit: .bytes)
        // Wait until polling has run at least once (callCount goes from 0 to >0)
        let ran = await TestHelpers.eventually(timeout: 3.0) {
            await stats.callCount > 0
        }
        #expect(ran, "Polling loop should have run at least once")
        #expect(vm.menuText == "0.0\n0.0")
        vm.stopPolling()
    }

    @Test("Stop polling cancels task and poll count stops increasing")
    func stopPollingCancelsStat() async {
        let stats = MockSystemStatsMonitor()
        let vm = SystemMonitorViewModel(
            systemStatsMonitor: stats,
            netTrafficStat: MockNetworkTraffic(),
            networkInterfaceManager: MockNetworkInterface()
        )
        vm.startPolling(interval: .oneSecond, unit: .bytes)

        // Wait until at least one poll cycle ran
        await TestHelpers.eventually(timeout: 3.0) {
            await stats.callCount > 0
        }

        vm.stopPolling()
        let countAfterStop = await stats.callCount

        // After stopping, count should not increase (wait briefly and check)
        let stable = await TestHelpers.eventually(timeout: 0.3) {
            await stats.callCount == countAfterStop
        }
        let finalCount = await stats.callCount
        #expect(stable, "Poll count should stabilize after stopPolling")
        #expect(finalCount == countAfterStop, "No more polls after stopPolling")
    }

    @Test("Restarting polling on the SAME instance never publishes the stale generation")
    func restartPollingNoStalePublish() async {
        // The first poll is held in flight; restarting the same view model must invalidate it so it cannot
        // publish when it finally returns. (Previously this test built a *new* view model, so it could never
        // observe a polling-generation race at all.)
        let stats = GatedSystemStatsMonitor(staleCPU: 0.1, freshCPU: 0.9)
        let vm = SystemMonitorViewModel(
            systemStatsMonitor: stats,
            netTrafficStat: MockNetworkTraffic(),
            networkInterfaceManager: MockNetworkInterface()
        )
        let published = ValueRecorder()
        let cancellable = vm.$cpuUsage.sink { published.record($0) }
        defer { cancellable.cancel() }

        vm.startPolling(interval: .thirtySeconds, unit: .bytes)
        let firstPollEntered = await TestHelpers.eventually { await stats.cpuCallCount >= 1 }
        #expect(firstPollEntered, "First poll must reach the CPU stat provider")

        // Restart on the very same instance: bumps the polling generation and cancels the previous task.
        vm.startPolling(interval: .thirtySeconds, unit: .bytes)

        // Let the stale poll finish all its work. It must not touch the published values.
        await stats.releaseCPUCall(0)
        let staleFinished = await TestHelpers.eventually { await stats.batteryCallCount >= 1 }
        #expect(staleFinished, "Stale poll should have finished its stat calls")
        // Drain the main actor so any (buggy) stale publish would already be visible.
        await Task { @MainActor in }.value
        await Task { @MainActor in }.value

        #expect(!published.values.contains(0.1), "Stale generation published its value: \(published.values)")
        #expect(vm.cpuUsage == 0.0, "Stale generation must not update cpuUsage, got \(vm.cpuUsage)")

        // The restarted generation is still held; release it and confirm it wins.
        await stats.releaseCPUCall(1)
        let freshPublished = await TestHelpers.eventually { await MainActor.run { vm.cpuUsage == 0.9 } }
        #expect(freshPublished, "Restarted polling generation must publish the fresh value")
        #expect(!published.values.contains(0.1))
        #expect(published.values.last == 0.9)

        vm.stopPolling()
    }

    @Test("batteryHasBattery reflects battery info from monitor")
    func batteryHasBatteryReflected() async {
        let noBattery = MockSystemStatsMonitor(batteryInfo: .none)
        let vm = SystemMonitorViewModel(
            systemStatsMonitor: noBattery,
            netTrafficStat: MockNetworkTraffic(),
            networkInterfaceManager: MockNetworkInterface()
        )
        vm.startPolling(interval: .oneSecond, unit: .bytes)
        await TestHelpers.eventually(timeout: 3.0) {
            await MainActor.run { !vm.batteryHasBattery }
        }
        #expect(!vm.batteryHasBattery)
        vm.stopPolling()
    }
}

// MARK: - Nonisolated cancel handle

/// The handle is written from the MainActor (`pollingTask.didSet`) and read/cancelled from `deinit`,
/// so it must stay race-free without an actor hop.
@Suite("CancelHandle concurrency")
struct CancelHandleConcurrencyTests {
    @Test("200 parallel assignments and cancels never lose the stored task", .timeLimit(.minutes(1)))
    func parallelSetAndCancelStress() async {
        let handle = CancelHandle()

        await withTaskGroup(of: Void.self) { group in
            for index in 0 ..< 200 {
                group.addTask {
                    if index.isMultiple(of: 2) {
                        handle.task = Task {}
                    } else {
                        handle.cancel()
                    }
                }
            }
        }

        // Whatever survived the stress, cancel() must cancel exactly the currently stored task.
        let stored = Task {}
        handle.task = stored
        handle.cancel()
        #expect(stored.isCancelled, "cancel() must cancel the currently stored task")
        #expect(handle.task != nil, "Cancelling must not drop the stored task")

        handle.task = nil
        #expect(handle.task == nil)
    }
}
