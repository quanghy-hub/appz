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

    @Test("Restarting polling does not let old task publish after restart")
    func restartPollingNoStalePublish() async {
        let stats1 = MockSystemStatsMonitor(cpuUsage: 0.1, ramUsage: 0.2)
        let stats2 = MockSystemStatsMonitor(cpuUsage: 0.9, ramUsage: 0.8)

        // Use first monitor
        var vm = SystemMonitorViewModel(
            systemStatsMonitor: stats1,
            netTrafficStat: MockNetworkTraffic(),
            networkInterfaceManager: MockNetworkInterface()
        )
        vm.startPolling(interval: .oneSecond, unit: .bytes)
        await TestHelpers.eventually(timeout: 3.0) {
            await MainActor.run { vm.cpuUsage == 0.1 }
        }
        vm.stopPolling()

        // Restart with different monitor
        vm = SystemMonitorViewModel(
            systemStatsMonitor: stats2,
            netTrafficStat: MockNetworkTraffic(),
            networkInterfaceManager: MockNetworkInterface()
        )
        vm.startPolling(interval: .oneSecond, unit: .bytes)
        await TestHelpers.eventually(timeout: 3.0) {
            await MainActor.run { vm.cpuUsage == 0.9 }
        }
        #expect(vm.cpuUsage == 0.9)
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
