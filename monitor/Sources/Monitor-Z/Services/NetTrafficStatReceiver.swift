import Foundation

/// A snapshot of one network interface as returned by the injectable scan closure.
struct IfaceSnapshot: Sendable {
    let name: String
    /// IFF_LOOPBACK, IFF_UP etc. from `ifa_flags`
    let flags: Int32
    let inBytes: UInt32
    let outBytes: UInt32
}

/// Actor that reads network interface traffic statistics using POSIX getifaddrs() API.
/// Computes upload/download speed as bytes-per-second delta between successive polls.
/// Handles counter overflow (UInt32 wrap-around) gracefully.
/// Uses Swift value types (struct NetTrafficStat) for Sendable safety.
actor NetTrafficStatReceiver {
    private var stats: [String: NetTrafficStat] = [:]

    /// Injectable scan closure. Default uses the real getifaddrs(3) syscall.
    /// Test doubles return canned [(name, flags, inBytes, outBytes)] snapshots.
    private let scan: @Sendable () -> [IfaceSnapshot]

    /// Injectable clock. Default uses `Date()`. Tests pass a fake advancing clock.
    private let now: @Sendable () -> Date

    init(
        scan: (@Sendable () -> [IfaceSnapshot])? = nil,
        now: (@Sendable () -> Date)? = nil
    ) {
        self.scan = scan ?? NetTrafficStatReceiver.realScan
        self.now = now ?? { Date() }
    }

    /// Retrieves the upload and download speed for a specific interface.
    /// Performs interface name lookup and uses the delta computation from successive polls.
    func getSpeed(for interfaceName: String) -> (upload: Double, download: Double)? {
        _ = updateStats()
        guard let stat = stats[interfaceName] else { return nil }
        return (upload: stat.outBytesPerSec, download: stat.inBytesPerSec)
    }

    private func updateStats() -> [String: NetTrafficStat]? {
        let snapshots = scan()
        let currentTime = now()
        var seenInterfaces = Set<String>()

        for iface in snapshots {
            let name = iface.name
            let flags = iface.flags

            if (flags & IFF_LOOPBACK) != 0 {
                continue
            }

            seenInterfaces.insert(name)
            var stat = stats[name] ?? NetTrafficStat()

            let currentIBytes = iface.inBytes
            let currentOBytes = iface.outBytes

            if stat.hasPrevious, let lastTime = stat.lastTime, (flags & IFF_UP) != 0 {
                let elapsed = currentTime.timeIntervalSince(lastTime)

                // Distinguish a genuine UInt32 wrap (previous counter near UInt32.max, so the
                // wrap delta is small/plausible) from a counter RESET (interface/driver restart:
                // a mid-range counter drops to near zero). A reset must report 0 this tick; treating
                // it as a wrap would fabricate a multi-GB/s spike.
                let deltaInBytes = Self.counterDelta(current: currentIBytes, last: stat.lastInBytes, elapsed: elapsed)
                let deltaOutBytes = Self.counterDelta(current: currentOBytes, last: stat.lastOutBytes, elapsed: elapsed)

                // Avoid division by zero or negative elapsed
                guard elapsed > 0 else {
                    stat.inBytesPerSec = 0.0
                    stat.outBytesPerSec = 0.0
                    stat.lastInBytes = currentIBytes
                    stat.lastOutBytes = currentOBytes
                    stat.lastTime = currentTime
                    stats[name] = stat
                    continue
                }

                // Avoid artificial 1e-3 bias; clamp elapsed to minimum 0.1s for stable rates
                let divisor = max(elapsed, 0.1)
                let speedIn = Double(deltaInBytes) / divisor
                let speedOut = Double(deltaOutBytes) / divisor

                if elapsed > 60.0 {
                    stat.inBytesPerSec = 0.0
                    stat.outBytesPerSec = 0.0
                } else {
                    stat.inBytesPerSec = speedIn
                    stat.outBytesPerSec = speedOut
                }
            } else {
                stat.inBytesPerSec = 0.0
                stat.outBytesPerSec = 0.0
                stat.hasPrevious = true
            }

            stat.lastInBytes = currentIBytes
            stat.lastOutBytes = currentOBytes
            stat.lastTime = currentTime

            stats[name] = stat
        }

        // Prune disappeared interfaces to prevent unbounded growth on hotplug
        for key in stats.keys where !seenInterfaces.contains(key) {
            stats.removeValue(forKey: key)
        }

        return stats
    }

    /// Bytes transferred since `last`, or 0 when the drop looks like a counter reset rather than a wrap.
    /// A wrap is only accepted when the previous value was in the upper half of the UInt32 range
    /// (near UInt32.max) and the wrapped delta implies a physically plausible rate (<= 10 GB/s).
    static func counterDelta(current: UInt32, last: UInt32, elapsed: TimeInterval) -> Int {
        guard current < last else { return Int(current - last) }
        // +1 accounts for 0 in the wrap-around arithmetic.
        let wrapDelta = Int64(current) + Int64(UInt32.max) + 1 - Int64(last)
        let nearMax = last > UInt32.max / 2
        let divisor = max(elapsed, 0.1)
        let plausibleRate = Double(wrapDelta) / divisor <= 10_000_000_000.0
        return nearMax && plausibleRate ? Int(wrapDelta) : 0
    }

    // MARK: - Real scan using getifaddrs(3)

    private static func realScan() -> [IfaceSnapshot] {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0 else {
            logger.warning("NetTrafficStatReceiver: getifaddrs failed")
            return []
        }
        defer { freeifaddrs(ifaddr) }

        var results: [IfaceSnapshot] = []
        var ptr = ifaddr

        while ptr != nil {
            defer { ptr = ptr?.pointee.ifa_next }
            guard let interface = ptr?.pointee, let address = interface.ifa_addr else { continue }

            let name = String(cString: interface.ifa_name)
            let family = address.pointee.sa_family
            let flags = Int32(interface.ifa_flags)

            if family == UInt8(AF_LINK), let data = interface.ifa_data {
                let ifData = data.assumingMemoryBound(to: if_data.self).pointee
                results.append(IfaceSnapshot(
                    name: name,
                    flags: flags,
                    inBytes: ifData.ifi_ibytes,
                    outBytes: ifData.ifi_obytes
                ))
            }
        }

        return results
    }
}

/// Provides network interface traffic statistics.
protocol NetworkTrafficProviding: Sendable {
    func getSpeed(for interfaceName: String) async -> (upload: Double, download: Double)?
}

extension NetTrafficStatReceiver: NetworkTrafficProviding {}
