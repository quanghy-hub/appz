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
/// `callIndex` is protected by a lock so it is safe to mutate from actor context (Swift 6).
final class FakeCPUInfoProvider: CPUInfoProviding, @unchecked Sendable {
    private let samples: [[CPUSample]]
    private var _callIndex = 0
    private let lock = NSLock()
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
        let idx = lock.withLock { () -> Int in
            let i = _callIndex
            _callIndex += 1
            return i
        }
        let cpus = samples[min(idx, samples.count - 1)]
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

/// Fake page-size provider for testing host_page_size error handling.
final class FakePageSizeProvider: PageSizeProviding {
    private let pageSize: vm_size_t
    private let result: kern_return_t

    init(pageSize: vm_size_t = 4096, result: kern_return_t = KERN_SUCCESS) {
        self.pageSize = pageSize
        self.result = result
    }

    func getPageSize(host _: host_t) -> (vm_size_t, kern_return_t) {
        (pageSize, result)
    }
}

/// Fake Mach host port provider: counts acquisitions/releases so port-right leaks are observable.
final class FakeHostPortProvider: MachHostPortProviding, @unchecked Sendable {
    private let lock = NSLock()
    private var _acquireCount = 0
    private var _releasedPorts: [host_t] = []
    private let port: host_t

    init(port: host_t = 42) {
        self.port = port
    }

    var acquireCount: Int {
        lock.withLock { _acquireCount }
    }

    var releasedPorts: [host_t] {
        lock.withLock { _releasedPorts }
    }

    func acquireHostPort() -> host_t {
        lock.withLock {
            _acquireCount += 1
            return port
        }
    }

    func releaseHostPort(_ port: host_t) {
        lock.withLock { _releasedPorts.append(port) }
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

    // MARK: - RAM Tests (E4 / J2b)

    @Test("RAM returns 0 when provider fails")
    func ramProviderFailureReturnsZero() async {
        let provider = FakeMemStatsProvider(fail: true)
        let monitor = SystemStatsMonitor(memStatsProvider: provider)
        let ram = await monitor.getRAMUsage()
        #expect(ram == 0.0)
    }

    @Test("RAM returns 0 when host_page_size fails (kern_return_t checked)")
    func ramPageSizeFailureReturnsZero() async {
        let memProvider = FakeMemStatsProvider(active: 100, wired: 50, compressed: 50)
        let psProvider = FakePageSizeProvider(pageSize: 0, result: KERN_FAILURE)
        let monitor = SystemStatsMonitor(memStatsProvider: memProvider, pageSizeProvider: psProvider)
        let ram = await monitor.getRAMUsage()
        // host_page_size failed -> safe return 0
        #expect(ram == 0.0)
    }

    @Test("RAM returns 0 when host_page_size returns 0 size with success")
    func ramPageSizeZeroReturnsZero() async {
        let memProvider = FakeMemStatsProvider(active: 100, wired: 50, compressed: 50)
        let psProvider = FakePageSizeProvider(pageSize: 0, result: KERN_SUCCESS)
        let monitor = SystemStatsMonitor(memStatsProvider: memProvider, pageSizeProvider: psProvider)
        let ram = await monitor.getRAMUsage()
        #expect(ram == 0.0)
    }

    @Test("RAM usage produces exact ratio for canned page counts and canned physical memory")
    func ramUsageExactRatio() async {
        // active=100, wired=50, compressed=50, pageSize=4096:
        // usedMemory = (100 + 50 + 50) * 4096 = 200 * 4096 = 819_200 bytes.
        // With canned physical memory = 1_000_000 bytes:
        // usage = 819_200 / 1_000_000 = 0.8192 exactly.
        let memProvider = FakeMemStatsProvider(active: 100, wired: 50, compressed: 50)
        let psProvider = FakePageSizeProvider(pageSize: 4096, result: KERN_SUCCESS)
        let monitor = SystemStatsMonitor(
            memStatsProvider: memProvider,
            pageSizeProvider: psProvider,
            totalRAM: 1_000_000
        )
        let usage = await monitor.getRAMUsage()
        #expect(abs(usage - 0.8192) < 1e-9, "RAM usage should exactly equal 0.8192 (got \(usage))")
    }

    @Test("RAM usage is 0 when all page counts are 0")
    func ramUsageZeroPages() async {
        let provider = FakeMemStatsProvider(active: 0, wired: 0, compressed: 0)
        let psProvider = FakePageSizeProvider(pageSize: 4096, result: KERN_SUCCESS)
        let monitor = SystemStatsMonitor(memStatsProvider: provider, pageSizeProvider: psProvider)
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

    // MARK: - Mach host port (fix 5)

    @Test("Mach host port is acquired once and reused across polls (no per-poll port leak)")
    func hostPortAcquiredOnce() async {
        let hostPorts = FakeHostPortProvider()
        let cpuProvider = FakeCPUInfoProvider(samples: [[CPUSample(user: 1, system: 1, idle: 1, nice: 0)]])
        let monitor = SystemStatsMonitor(
            cpuInfoProvider: cpuProvider,
            memStatsProvider: FakeMemStatsProvider(active: 1, wired: 1, compressed: 1),
            pageSizeProvider: FakePageSizeProvider(pageSize: 4096),
            hostPortProvider: hostPorts,
            totalRAM: 1_000_000
        )

        for _ in 0 ..< 3 {
            _ = await monitor.getCPUUsage()
            _ = await monitor.getRAMUsage()
        }

        #expect(
            hostPorts.acquireCount == 1,
            "mach_host_self() must be cached, got \(hostPorts.acquireCount) acquisitions"
        )
        #expect(hostPorts.releasedPorts.isEmpty, "The cached port must stay valid while polling")
    }

    @Test("cleanup releases the cached Mach host port exactly once")
    func cleanupReleasesHostPortOnce() async {
        let hostPorts = FakeHostPortProvider()
        let monitor = SystemStatsMonitor(
            memStatsProvider: FakeMemStatsProvider(active: 1, wired: 1, compressed: 1),
            pageSizeProvider: FakePageSizeProvider(pageSize: 4096),
            hostPortProvider: hostPorts,
            totalRAM: 1_000_000
        )

        _ = await monitor.getRAMUsage()
        #expect(hostPorts.acquireCount == 1)

        await monitor.cleanup()
        await monitor.cleanup()

        #expect(
            hostPorts.releasedPorts == [42],
            "Port right must be released exactly once, got \(hostPorts.releasedPorts)"
        )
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
