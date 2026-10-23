import Foundation
import SystemConfiguration

/// Resolves the primary network interface using SystemConfiguration.
/// Caches the result for 10 seconds to reduce SCDynamicStore overhead.
/// Thread-safe via actor isolation; manages CF memory correctly.
actor NetworkInterfaceManager {
    private var primaryInterface: String?
    private var lastCheckedAt = Date.distantPast
    private let cacheTTL: TimeInterval = 10.0

    init() {}

    func getPrimaryInterface() -> String? {
        let now = Date()
        if primaryInterface == nil || now.timeIntervalSince(lastCheckedAt) >= cacheTTL {
            primaryInterface = findPrimaryInterface()
            lastCheckedAt = now
        }
        return primaryInterface
    }

    /// Forces cache invalidation (useful for testing or network change events).
    func invalidateCache() {
        primaryInterface = nil
        lastCheckedAt = .distantPast
    }

    private nonisolated func findPrimaryInterface() -> String? {
        guard let storeRef = SCDynamicStoreCreate(nil, "FindCurrentInterfaceIpMac" as CFString, nil, nil),
              let global = SCDynamicStoreCopyValue(
                  storeRef,
                  "State:/Network/Global/IPv4" as CFString
              )
        else {
            return nil
        }
        return (global as? NSDictionary)?.value(forKey: "PrimaryInterface") as? String
    }
}

/// Protocol for testability.
protocol NetworkInterfaceProviding: Sendable {
    func getPrimaryInterface() async -> String?
}

extension NetworkInterfaceManager: NetworkInterfaceProviding {}
