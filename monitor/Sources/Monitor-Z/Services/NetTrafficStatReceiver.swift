import Foundation

/// Actor that reads network interface traffic statistics using POSIX getifaddrs() API.
/// Computes upload/download speed as bytes-per-second delta between successive polls.
/// Handles counter overflow (UInt32 wrap-around) gracefully.
/// Uses Swift value types (struct NetTrafficStat) for Sendable safety.
public actor NetTrafficStatReceiver {
    private var stats: [String: NetTrafficStat] = [:]

    public init() {}

    public func reset() {
        stats.removeAll()
    }

    /// Retrieves the upload and download speed for a specific interface.
    /// Performs interface name lookup and uses the delta computation from successive polls.
    public func getSpeed(for interfaceName: String) -> (upload: Double, download: Double)? {
        _ = updateStats()
        guard let stat = stats[interfaceName] else { return nil }
        return (upload: stat.outBytesPerSec, download: stat.inBytesPerSec)
    }

    private func updateStats() -> [String: NetTrafficStat]? {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0 else {
            logger.warning("NetTrafficStatReceiver: getifaddrs failed")
            return stats
        }
        defer { freeifaddrs(ifaddr) }

        let now = Date()
        var seenInterfaces = Set<String>()
        var ptr = ifaddr

        while ptr != nil {
            defer { ptr = ptr?.pointee.ifa_next }
            guard let interface = ptr?.pointee else { continue }
            guard let address = interface.ifa_addr else { continue }

            let name = String(cString: interface.ifa_name)
            let family = address.pointee.sa_family

            let flags = Int32(interface.ifa_flags)
            if (flags & IFF_LOOPBACK) != 0 {
                continue
            }

            if family == UInt8(AF_LINK) {
                if let data = interface.ifa_data {
                    seenInterfaces.insert(name)
                    let ifData = data.assumingMemoryBound(to: if_data.self).pointee

                    var stat = stats[name] ?? NetTrafficStat()

                    let currentIBytes = ifData.ifi_ibytes
                    let currentOBytes = ifData.ifi_obytes

                    if stat.hasPrevious, let lastTime = stat.lastTime, (flags & IFF_UP) != 0 {
                        let elapsed = now.timeIntervalSince(lastTime)
                        stat.deltaTimeSec = elapsed

                        // Handles counter overflow (UInt32 wrap-around) correctly: +1 accounts for 0
                        if currentIBytes < stat.lastInBytes {
                            stat
                                .deltaInBytes =
                                Int(Int64(currentIBytes) + Int64(UInt32.max) + 1 - Int64(stat.lastInBytes))
                        } else {
                            stat.deltaInBytes = Int(currentIBytes - stat.lastInBytes)
                        }

                        // Handles counter overflow (UInt32 wrap-around) correctly
                        if currentOBytes < stat.lastOutBytes {
                            stat.deltaOutBytes =
                                Int(Int64(currentOBytes) + Int64(UInt32.max) + 1 - Int64(stat.lastOutBytes))
                        } else {
                            stat.deltaOutBytes = Int(currentOBytes - stat.lastOutBytes)
                        }

                        // Avoid artificial 1e-3 bias; clamp elapsed to minimum 0.1s for stable rates
                        let divisor = max(elapsed, 0.1)
                        let speedIn = Double(stat.deltaInBytes) / divisor
                        let speedOut = Double(stat.deltaOutBytes) / divisor

                        if elapsed > 60.0 {
                            stat.inBytesPerSec = 0.0
                            stat.outBytesPerSec = 0.0
                        } else {
                            stat.inBytesPerSec = speedIn
                            stat.outBytesPerSec = speedOut
                        }
                    } else {
                        stat.deltaTimeSec = 0.0
                        stat.deltaInBytes = 0
                        stat.deltaOutBytes = 0
                        stat.inBytesPerSec = 0.0
                        stat.outBytesPerSec = 0.0
                        stat.hasPrevious = true
                    }

                    stat.lastInBytes = currentIBytes
                    stat.lastOutBytes = currentOBytes
                    stat.lastTime = now

                    stats[name] = stat
                }
            }
        }

        // Prune disappeared interfaces to prevent unbounded growth on hotplug
        for key in stats.keys where !seenInterfaces.contains(key) {
            stats.removeValue(forKey: key)
        }

        return stats
    }
}

/// Provides network interface traffic statistics.
protocol NetworkTrafficProviding: Sendable {
    func getSpeed(for interfaceName: String) async -> (upload: Double, download: Double)?
    func reset() async
}

extension NetTrafficStatReceiver: NetworkTrafficProviding {}
