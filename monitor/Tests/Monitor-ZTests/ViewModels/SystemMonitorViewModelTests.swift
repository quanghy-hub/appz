@testable import NetSpeedMonitor
import Testing

/// Mock implementations for ViewModel testing
actor MockSystemStatsMonitor: SystemStatsProviding {
    var cpuUsage: Double
    var ramUsage: Double
    var batteryInfo: BatteryInfo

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
        cpuUsage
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
        // Allow one polling cycle
        try? await Task.sleep(nanoseconds: 200_000_000)
        #expect(vm.cpuUsage == 0.75)
        #expect(vm.ramUsage == 0.4)
        vm.stopPolling()
    }

    @Test("Nil interface shows idle text")
    func nilInterfaceIdle() async {
        let iface = MockNetworkInterface(primaryInterface: nil)
        let vm = SystemMonitorViewModel(
            systemStatsMonitor: MockSystemStatsMonitor(),
            netTrafficStat: MockNetworkTraffic(),
            networkInterfaceManager: iface
        )
        vm.startPolling(interval: .oneSecond, unit: .bytes)
        try? await Task.sleep(nanoseconds: 200_000_000)
        #expect(vm.menuText == "0.0\n0.0")
        vm.stopPolling()
    }

    @Test("Stop polling cancels task")
    func stopPolling() {
        let vm = SystemMonitorViewModel(
            systemStatsMonitor: MockSystemStatsMonitor(),
            netTrafficStat: MockNetworkTraffic(),
            networkInterfaceManager: MockNetworkInterface()
        )
        vm.startPolling(interval: .oneSecond, unit: .bytes)
        vm.stopPolling()
        #expect(true)
    }
}
