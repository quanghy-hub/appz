import Foundation

// MARK: - Shared mock providers for SystemMonitorViewModel

/// A controllable fake for SystemStatsProviding, shared across test suites.
actor FakeSystemStatsMonitor: SystemStatsProviding {
    var cpuUsage: Double
    var ramUsage: Double
    var batteryInfo: BatteryInfo

    init(
        cpuUsage: Double = 0.0,
        ramUsage: Double = 0.0,
        batteryInfo: BatteryInfo = BatteryInfo(level: 1.0, isCharging: false, isPluggedIn: false)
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

/// A controllable fake for NetworkTrafficProviding, shared across test suites.
actor FakeNetworkTraffic: NetworkTrafficProviding {
    var speed: (upload: Double, download: Double)? = (upload: 0, download: 0)

    func getSpeed(for _: String) async -> (upload: Double, download: Double)? {
        speed
    }

    func reset() async {
        speed = nil
    }
}

/// A controllable fake for NetworkInterfaceProviding, shared across test suites.
actor FakeNetworkInterface: NetworkInterfaceProviding {
    var primaryInterface: String?

    init(primaryInterface: String? = "en0") {
        self.primaryInterface = primaryInterface
    }

    func getPrimaryInterface() async -> String? {
        primaryInterface
    }
}
