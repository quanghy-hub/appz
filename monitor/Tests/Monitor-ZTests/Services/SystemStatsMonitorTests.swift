import Darwin
import Foundation
import Testing

// MARK: - CPU tick sample struct

struct CPUSample {
    let user: Int32
    let system: Int32
    let idle: Int32
    let nice: Int32
}

// MARK: - Test doubles

/// Build a Mach-VM-allocated fake processor_info_array_t-compatible buffer from tick values.
/// Must use vm_allocate because SystemStatsMonitor calls vm_deallocate on the pointer.
func makeMachCPUBuffer(cpus: [CPUSample]) -> processor_info_array_t? {
    let stateCount = Int(CPU_STATE_MAX)
    let total = cpus.count * stateCount
    let byteSize = total * MemoryLayout<integer_t>.stride
    var addr: vm_address_t = 0
    guard vm_allocate(mach_task_self_, &addr, vm_size_t(byteSize), VM_FLAGS_ANYWHERE) == KERN_SUCCESS else {
        return nil
    }
    let buffer = UnsafeMutablePointer<integer_t>(bitPattern: addr)!
    for (i, cpu) in cpus.enumerated() {
        let offset = i * stateCount
        buffer[offset + Int(CPU_STATE_USER)] = integer_t(cpu.user)
        buffer[offset + Int(CPU_STATE_SYSTEM)] = integer_t(cpu.system)
        buffer[offset + Int(CPU_STATE_IDLE)] = integer_t(cpu.idle)
        buffer[offset + Int(CPU_STATE_NICE)] = integer_t(cpu.nice)
    }
    return buffer
}

/// Fake CPU info provider that returns canned tick samples sequentially.
final class FakeCPUInfoProvider: CPUInfoProviding {
    private let samples: [[CPUSample]]
    private var callIndex = 0
    private let shouldFail: Bool

    init(samples: [[CPUSample]], fail: Bool = false) {
        self.samples = samples
        shouldFail = fail
    }

    func getCPUInfo(
        host _: host_t,
        numCPUs: inout natural_t,
        cpuInfo: inout processor_info_array_t?,
        cpuInfoCount: inout mach_msg_type_number_t
    ) -> kern_return_t {
        if shouldFail {
            return KERN_FAILURE
        }
        let cpus = samples[min(callIndex, samples.count - 1)]
        callIndex += 1
        guard let buf = makeMachCPUBuffer(cpus: cpus) else { return KERN_FAILURE }
        let stateCount = Int(CPU_STATE_MAX)
        numCPUs = natural_t(cpus.count)
        cpuInfo = buf
        cpuInfoCount = mach_msg_type_number_t(cpus.count * stateCount)
        return KERN_SUCCESS
    }
}

/// Fake memory stats provider.
final class FakeMemStatsProvider: MemStatsProviding {
    var active: UInt32
    var wired: UInt32
    var compressed: UInt32
    var shouldFail: Bool

    init(active: UInt32 = 0, wired: UInt32 = 0, compressed: UInt32 = 0, fail: Bool = false) {
        self.active = active
        self.wired = wired
        self.compressed = compressed
        shouldFail = fail
    }

    func getMemStats(
        host _: host_t,
        stats: inout vm_statistics64_data_t,
        count _: inout mach_msg_type_number_t
    ) -> kern_return_t {
        if shouldFail {
            return KERN_FAILURE
        }
        stats.active_count = active
        stats.wire_count = wired
        stats.compressor_page_count = compressed
        return KERN_SUCCESS
    }
}

@Suite("SystemStatsMonitor Tests")
struct SystemStatsMonitorTests {
    // MARK: - CPU Tests (E4)

    @Test("First CPU sample returns 0 (no previous baseline)")
    func cpuFirstSampleZero() async {
        let provider = FakeCPUInfoProvider(samples: [
            [CPUSample(user: 100, system: 50, idle: 850, nice: 0)]
        ])
        let monitor = SystemStatsMonitor(cpuInfoProvider: provider)

        // First call: no previous → 0
        let usage = await monitor.getCPUUsage()
        #expect(usage == 0.0)
    }

    @Test("CPU usage computed correctly between two samples")
    func cpuUsageDeltaCorrect() async {
        // Sample 1: user=100, system=50, idle=850, nice=0
        // Sample 2: user=200, system=100, idle=1500, nice=0
        // delta: user=100, system=50, idle=650, nice=0 → total=800, active=150
        // usage = 150/800 = 0.1875
        let provider = FakeCPUInfoProvider(samples: [
            [CPUSample(user: 100, system: 50, idle: 850, nice: 0)],
            [CPUSample(user: 200, system: 100, idle: 1500, nice: 0)]
        ])
        let monitor = SystemStatsMonitor(cpuInfoProvider: provider)

        _ = await monitor.getCPUUsage() // seed (sample 1)
        let usage = await monitor.getCPUUsage() // delta (sample 2)

        let expected = 150.0 / 800.0
        #expect(abs(usage - expected) < 0.001)
    }

    @Test("CPU returns 0 when provider fails")
    func cpuProviderFailureReturnsZero() async {
        let provider = FakeCPUInfoProvider(samples: [], fail: true)
        let monitor = SystemStatsMonitor(cpuInfoProvider: provider)
        let usage = await monitor.getCPUUsage()
        #expect(usage == 0.0)
    }

    @Test("CPU usage clamped to 0.0...1.0")
    func cpuUsageClamped() async {
        let provider = FakeCPUInfoProvider(samples: [
            [CPUSample(user: 0, system: 0, idle: 100, nice: 0)],
            [CPUSample(user: 200, system: 0, idle: 0, nice: 0)]
        ])
        let monitor = SystemStatsMonitor(cpuInfoProvider: provider)
        _ = await monitor.getCPUUsage()
        let usage = await monitor.getCPUUsage()
        #expect(usage >= 0.0)
        #expect(usage <= 1.0)
    }

    @Test("CPU usage with zero total delta returns 0")
    func cpuZeroTotalDeltaReturnsZero() async {
        // Both samples identical → delta=0 → returns 0
        let sample = [CPUSample(user: 100, system: 50, idle: 850, nice: 0)]
        let provider = FakeCPUInfoProvider(samples: [sample, sample])
        let monitor = SystemStatsMonitor(cpuInfoProvider: provider)
        _ = await monitor.getCPUUsage()
        let usage = await monitor.getCPUUsage()
        #expect(usage == 0.0)
    }

    // MARK: - RAM Tests (E4)

    @Test("RAM returns 0 when provider fails")
    func ramProviderFailureReturnsZero() async {
        let provider = FakeMemStatsProvider(fail: true)
        let monitor = SystemStatsMonitor(memStatsProvider: provider)
        let ram = await monitor.getRAMUsage()
        #expect(ram == 0.0)
    }

    @Test("RAM usage is in [0, 1] with canned page counts")
    func ramUsageInRange() async {
        let provider = FakeMemStatsProvider(active: 100, wired: 50, compressed: 50)
        let monitor = SystemStatsMonitor(memStatsProvider: provider)
        let usage = await monitor.getRAMUsage()
        #expect(usage >= 0.0)
        #expect(usage <= 1.0)
    }

    @Test("RAM usage is 0 when all page counts are 0")
    func ramUsageZeroPages() async {
        let provider = FakeMemStatsProvider(active: 0, wired: 0, compressed: 0)
        let monitor = SystemStatsMonitor(memStatsProvider: provider)
        let usage = await monitor.getRAMUsage()
        #expect(usage == 0.0)
    }

    // MARK: - Battery Tests (E1/E4)

    @Test("BatteryInfo.none has hasBattery=false")
    func batteryNoneHasBatteryFalse() {
        let noBattery = BatteryInfo.none
        #expect(noBattery.hasBattery == false)
        #expect(noBattery.level == 0.0)
        #expect(noBattery.isCharging == false)
        #expect(noBattery.isPluggedIn == false)
    }

    @Test("BatteryInfo default init has hasBattery=true for existing call sites")
    func batteryDefaultInitCompatibility() {
        let info = BatteryInfo(level: 0.8, isCharging: true, isPluggedIn: true)
        #expect(info.hasBattery == true)
        #expect(info.level == 0.8)
    }

    @Test("BatteryInfo explicit hasBattery=false works")
    func batteryExplicitHasBatteryFalse() {
        let info = BatteryInfo(level: 0.5, isCharging: false, isPluggedIn: false, hasBattery: false)
        #expect(info.hasBattery == false)
    }

    // MARK: - Cleanup / deinit (E4)

    @Test("cleanup() can be called multiple times without crashing")
    func cleanupIdempotent() async {
        let monitor = SystemStatsMonitor()
        await monitor.cleanup()
        await monitor.cleanup() // second call: previousCPUInfo is nil, so it's a no-op
    }

    @Test("cleanup() after getCPUUsage completes without crash")
    func cleanupAfterCPUUsage() async {
        let provider = FakeCPUInfoProvider(samples: [
            [CPUSample(user: 100, system: 50, idle: 850, nice: 0)]
        ])
        let monitor = SystemStatsMonitor(cpuInfoProvider: provider)
        _ = await monitor.getCPUUsage() // populates previousCPUInfo
        await monitor.cleanup() // should free exactly once
        // Verify second cleanup is safe
        await monitor.cleanup()
    }
}
