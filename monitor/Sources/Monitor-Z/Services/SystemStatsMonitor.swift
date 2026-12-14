import Darwin
import Foundation
import IOKit.ps

// MARK: - Injected provider protocols (for testability)

/// Protocol for injecting CPU tick data in tests.
protocol CPUInfoProviding {
    func getCPUInfo(
        host: host_t,
        numCPUs: inout natural_t,
        cpuInfo: inout processor_info_array_t?,
        cpuInfoCount: inout mach_msg_type_number_t
    ) -> kern_return_t
}

struct SystemCPUInfoProvider: CPUInfoProviding {
    func getCPUInfo(
        host: host_t,
        numCPUs: inout natural_t,
        cpuInfo: inout processor_info_array_t?,
        cpuInfoCount: inout mach_msg_type_number_t
    ) -> kern_return_t {
        host_processor_info(host, PROCESSOR_CPU_LOAD_INFO, &numCPUs, &cpuInfo, &cpuInfoCount)
    }
}

/// Protocol for injecting VM statistics in tests.
protocol MemStatsProviding {
    func getMemStats(
        host: host_t,
        stats: inout vm_statistics64_data_t,
        count: inout mach_msg_type_number_t
    ) -> kern_return_t
}

struct SystemMemStatsProvider: MemStatsProviding {
    func getMemStats(
        host: host_t,
        stats: inout vm_statistics64_data_t,
        count: inout mach_msg_type_number_t
    ) -> kern_return_t {
        withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
    }
}

/// Protocol for injecting page-size retrieval in tests.
protocol PageSizeProviding {
    /// Returns `(pageSize, kern_return_t)`.
    func getPageSize(host: host_t) -> (vm_size_t, kern_return_t)
}

struct SystemPageSizeProvider: PageSizeProviding {
    func getPageSize(host: host_t) -> (vm_size_t, kern_return_t) {
        var ps: vm_size_t = 0
        let kr = host_page_size(host, &ps)
        return (ps, kr)
    }
}

/// Acquires/releases the Mach host port. Injectable so tests can assert it is acquired once, not per poll.
protocol MachHostPortProviding: Sendable {
    func acquireHostPort() -> host_t
    func releaseHostPort(_ port: host_t)
}

struct SystemMachHostPortProvider: MachHostPortProviding {
    /// `mach_host_self()` hands out a send right that must be released with `mach_port_deallocate`.
    func acquireHostPort() -> host_t {
        mach_host_self()
    }

    func releaseHostPort(_ port: host_t) {
        mach_port_deallocate(mach_task_self_, port)
    }
}

/// Actor providing CPU, RAM, and battery statistics using Darwin/Mach kernel APIs.
/// CPU usage is computed as a delta between successive polling calls.
/// Properly deallocates Mach kernel pointers (processor_info_array_t) to prevent memory leaks.
actor SystemStatsMonitor {
    // MARK: - CPU Tracking State

    // nonisolated(unsafe): only mutated on the actor; the nonisolated deinit reads it once after the last use.
    private nonisolated(unsafe) var previousCPUInfo: processor_info_array_t?
    // nonisolated(unsafe): only mutated on the actor; the nonisolated deinit/teardown reads it once after last use.
    private nonisolated(unsafe) var previousCPUInfoCount: mach_msg_type_number_t = 0

    // MARK: - Mach host port

    /// `mach_host_self()` returns a send right that must be released with `mach_port_deallocate`.
    /// Acquiring it per poll (once a second) leaked one port right per second, so the monitor acquires
    /// exactly one host port and reuses it for its lifetime; `cleanup()`/`deinit` release it once.
    /// nonisolated(unsafe) for the same reason as `previousCPUInfo`: mutated on the actor, read once in deinit.
    private nonisolated(unsafe) var cachedHostPort: host_t?
    private nonisolated let hostPortProvider: any MachHostPortProviding

    // MARK: - Injected providers

    private let cpuInfoProvider: any CPUInfoProviding
    private let memStatsProvider: any MemStatsProviding
    private let pageSizeProvider: any PageSizeProviding
    /// Page size resolved once at init (host_page_size is invariant for the process lifetime).
    private let cachedPageSize: UInt64
    /// Latched when a walk finds no internal battery, so desktops skip the IOKit walk on every poll.
    /// Only set after several consecutive misses: one transient empty IOKit list at boot/wake
    /// must not hide the battery forever.
    private var knownNoBattery = false
    private var consecutiveNoBatteryMisses = 0
    private static let noBatteryMissThreshold = 3
    /// Last successfully computed values, kept and re-published on Mach failures/resets instead of 0.0.
    private var lastCPUUsage: Double = 0.0
    private var lastRAMUsage: Double = 0.0
    private var lastBatteryInfo: BatteryInfo = .none

    // MARK: - RAM

    /// Total physical RAM in bytes, resolved once at initialization (or injected for testing).
    private static func realTotalRAM() -> UInt64 {
        var size: size_t = MemoryLayout<UInt64>.size
        var memsize: UInt64 = 0
        let result = sysctlbyname("hw.memsize", &memsize, &size, nil, 0)
        if result != 0 {
            logger.warning("SystemStatsMonitor: sysctl hw.memsize failed with \(result)")
        }
        return memsize
    }

    private let totalRAM: UInt64

    // MARK: - Init

    init(
        cpuInfoProvider: (any CPUInfoProviding)? = nil,
        memStatsProvider: (any MemStatsProviding)? = nil,
        pageSizeProvider: (any PageSizeProviding)? = nil,
        hostPortProvider: (any MachHostPortProviding)? = nil,
        totalRAM: UInt64? = nil
    ) {
        self.cpuInfoProvider = cpuInfoProvider ?? SystemCPUInfoProvider()
        self.memStatsProvider = memStatsProvider ?? SystemMemStatsProvider()
        let resolvedPageSizeProvider = pageSizeProvider ?? SystemPageSizeProvider()
        self.pageSizeProvider = resolvedPageSizeProvider
        let resolvedHostPortProvider = hostPortProvider ?? SystemMachHostPortProvider()
        self.hostPortProvider = resolvedHostPortProvider
        self.totalRAM = totalRAM ?? SystemStatsMonitor.realTotalRAM()
        // Resolve host port + page size once here so polling never re-queries either.
        let port = resolvedHostPortProvider.acquireHostPort()
        cachedHostPort = port
        let (pageSize, pageSizeResult) = resolvedPageSizeProvider.getPageSize(host: port)
        if pageSizeResult != KERN_SUCCESS || pageSize == 0 {
            logger.warning("SystemStatsMonitor: host_page_size failed or returned 0 (\(pageSizeResult))")
            cachedPageSize = 0
        } else {
            cachedPageSize = UInt64(pageSize)
        }
    }

    /// The single cached host port; acquired on first use and released by `cleanup()`/`deinit`.
    private func hostPort() -> host_t {
        if let cachedHostPort {
            return cachedHostPort
        }
        let port = hostPortProvider.acquireHostPort()
        cachedHostPort = port
        return port
    }

    /// Drops the CPU delta base (e.g. when polling restarts or CPU sampling is re-enabled).
    /// The next sample only seeds a fresh base and re-publishes the last value, so usage is
    /// never averaged over the whole gap between polls.
    func resetCPUDeltaBase() {
        dropPreviousCPUInfo()
    }

    private func dropPreviousCPUInfo() {
        if let previousCPUInfo {
            let prevSize = vm_size_t(previousCPUInfoCount) * vm_size_t(MemoryLayout<integer_t>.stride)
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: previousCPUInfo), prevSize)
            self.previousCPUInfo = nil
            previousCPUInfoCount = 0
        }
    }

    // MARK: - CPU Usage (0.0 - 1.0)

    /// Computes CPU usage as a delta between successive polling calls.
    /// CPU ticks are compared between current state and previous state to calculate delta ticks.
    func getCPUUsage() -> Double {
        var numCPUs: natural_t = 0
        var cpuInfo: processor_info_array_t?
        var cpuInfoCount: mach_msg_type_number_t = 0

        let result = cpuInfoProvider.getCPUInfo(
            host: hostPort(),
            numCPUs: &numCPUs,
            cpuInfo: &cpuInfo,
            cpuInfoCount: &cpuInfoCount
        )

        guard result == KERN_SUCCESS, let cpuInfo else {
            if result != KERN_SUCCESS {
                logger.warning("SystemStatsMonitor: host_processor_info failed \(result)")
            }
            return lastCPUUsage
        }

        var totalUsage = 0.0
        var totalTicks = 0.0

        for i in 0 ..< Int(numCPUs) {
            let offset = Int(CPU_STATE_MAX) * i

            let userTicks = Double(cpuInfo[offset + Int(CPU_STATE_USER)])
            let systemTicks = Double(cpuInfo[offset + Int(CPU_STATE_SYSTEM)])
            let idleTicks = Double(cpuInfo[offset + Int(CPU_STATE_IDLE)])
            let niceTicks = Double(cpuInfo[offset + Int(CPU_STATE_NICE)])

            if let previousCPUInfo {
                let prevUser = Double(previousCPUInfo[offset + Int(CPU_STATE_USER)])
                let prevSystem = Double(previousCPUInfo[offset + Int(CPU_STATE_SYSTEM)])
                let prevIdle = Double(previousCPUInfo[offset + Int(CPU_STATE_IDLE)])
                let prevNice = Double(previousCPUInfo[offset + Int(CPU_STATE_NICE)])

                let deltaUser = userTicks - prevUser
                let deltaSystem = systemTicks - prevSystem
                let deltaIdle = idleTicks - prevIdle
                let deltaNice = niceTicks - prevNice

                let totalDelta = deltaUser + deltaSystem + deltaIdle + deltaNice
                if totalDelta > 0 {
                    totalUsage += (deltaUser + deltaSystem + deltaNice)
                    totalTicks += totalDelta
                }
            }
        }

        // Deallocate previous info before retaining current
        dropPreviousCPUInfo()

        previousCPUInfo = cpuInfo
        previousCPUInfoCount = cpuInfoCount

        // No delta yet (first sample after start/reset, or frozen counters): keep last published value.
        guard totalTicks > 0 else { return lastCPUUsage }
        lastCPUUsage = min(max(totalUsage / totalTicks, 0.0), 1.0)
        return lastCPUUsage
    }

    // MARK: - RAM Usage (0.0 - 1.0)

    /// Computes RAM usage by calculating active + wired + compressed memory
    /// and comparing it against the total physical memory.
    func getRAMUsage() -> Double {
        var count = mach_msg_type_number_t(
            MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size
        )
        var vmStats = vm_statistics64_data_t()

        let result = memStatsProvider.getMemStats(
            host: hostPort(),
            stats: &vmStats,
            count: &count
        )

        guard result == KERN_SUCCESS else {
            logger.warning("SystemStatsMonitor: host_statistics64 failed \(result)")
            return lastRAMUsage
        }

        guard cachedPageSize > 0 else { return lastRAMUsage }
        let pageSizeUInt64 = cachedPageSize

        let activeMemory = UInt64(vmStats.active_count) * pageSizeUInt64
        let wiredMemory = UInt64(vmStats.wire_count) * pageSizeUInt64
        let compressedMemory = UInt64(vmStats.compressor_page_count) * pageSizeUInt64

        let usedMemory = activeMemory + wiredMemory + compressedMemory

        guard totalRAM > 0 else { return lastRAMUsage }
        lastRAMUsage = min(max(Double(usedMemory) / Double(totalRAM), 0.0), 1.0)
        return lastRAMUsage
    }

    // MARK: - Battery Info

    /// Retrieves battery information using IOKit power source API.
    /// Returns `BatteryInfo.none` when no internal battery hardware is present (e.g. desktop Mac)
    /// or when IOPSCopyPowerSourcesInfo/list fails.
    func getBatteryInfo() -> BatteryInfo {
        if knownNoBattery { return lastBatteryInfo }
        guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(snapshot)?.takeRetainedValue() as? [CFTypeRef]
        else {
            return lastBatteryInfo
        }

        for source in sources {
            if let description = IOPSGetPowerSourceDescription(snapshot, source)
                .takeUnretainedValue() as? [String: Any]
            {
                // Skip non-internal-battery sources (e.g. UPS)
                let transport = description[kIOPSTransportTypeKey as String] as? String ?? ""
                guard transport == (kIOPSInternalType as String) ||
                    description[kIOPSTypeKey as String] as? String == (kIOPSInternalBatteryType as String)
                else {
                    continue
                }

                let currentCapacity = description[kIOPSCurrentCapacityKey as String] as? Int ?? 0
                let maxCapacity = description[kIOPSMaxCapacityKey as String] as? Int ?? 100
                let isCharging = description[kIOPSIsChargingKey as String] as? Bool ?? false

                let level = maxCapacity > 0 ? Double(currentCapacity) / Double(maxCapacity) : 0.0
                consecutiveNoBatteryMisses = 0
                lastBatteryInfo = BatteryInfo(
                    level: min(max(level, 0.0), 1.0),
                    isCharging: isCharging
                )
                return lastBatteryInfo
            }
        }

        // No internal battery source found: latch only after repeated consecutive misses, so one
        // transient empty list at boot/wake cannot hide a real battery forever. Until then keep
        // publishing the last known battery info (`.none` on a desktop that never had one).
        consecutiveNoBatteryMisses += 1
        if consecutiveNoBatteryMisses >= Self.noBatteryMissThreshold {
            knownNoBattery = true
        }
        return lastBatteryInfo
    }

    /// Explicit cleanup for Mach allocations; call before releasing actor if needed.
    func cleanup() {
        teardown()
    }

    deinit {
        // Deinit is nonisolated; Mach deallocation is safe off-actor because
        // previousCPUInfo is only mutated on the actor and deinit runs after actor isolation ends.
        teardown()
    }

    /// Shared teardown for cleanup()/deinit; idempotent (each piece is nil-checked).
    private nonisolated func teardown() {
        if let previousCPUInfo {
            let prevSize = vm_size_t(previousCPUInfoCount) * vm_size_t(MemoryLayout<integer_t>.stride)
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: previousCPUInfo), prevSize)
            self.previousCPUInfo = nil
            previousCPUInfoCount = 0
        }
        // Release the cached host port right exactly once.
        if let port = cachedHostPort {
            cachedHostPort = nil
            hostPortProvider.releaseHostPort(port)
        }
    }
}

/// Provides system resource statistics (CPU, RAM, battery).
protocol SystemStatsProviding: Sendable {
    func getCPUUsage() async -> Double
    func getRAMUsage() async -> Double
    func getBatteryInfo() async -> BatteryInfo
    func resetCPUDeltaBase() async
}

extension SystemStatsProviding {
    /// Default no-op so injected test doubles without a delta base keep compiling.
    func resetCPUDeltaBase() async {}
}

extension SystemStatsMonitor: SystemStatsProviding {}
