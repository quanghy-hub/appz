import Foundation
import os.log
import SystemConfiguration

/// Resolves the primary network interface using SystemConfiguration.
/// Caches the result for 10 seconds to reduce SCDynamicStore overhead.
/// Thread-safe via actor isolation; manages CF memory correctly.
actor NetworkInterfaceManager {
    private var primaryInterface: String?
    private var lastCheckedAt = Date.distantPast
    private let cacheTTL: TimeInterval = 10.0

    /// Closure that performs the actual SCDynamicStore lookup.
    /// Injected for testability; defaults to the real SCDynamicStore implementation.
    private let interfaceLookup: @Sendable () -> String?

    /// Tracks the last logged state to avoid spamming the log on every tick.
    private var lastLookupSucceeded: Bool?

    init(interfaceLookup: (@Sendable () -> String?)? = nil) {
        self.interfaceLookup = interfaceLookup ?? {
            NetworkInterfaceManager.scDynamicStoreLookup()
        }
    }

    func getPrimaryInterface() -> String? {
        let now = Date()
        if primaryInterface == nil || now.timeIntervalSince(lastCheckedAt) >= cacheTTL {
            let result = interfaceLookup()
            let succeeded = result != nil
            if succeeded != lastLookupSucceeded {
                if !succeeded {
                    logger.warning(
                        "NetworkInterfaceManager: SCDynamicStore lookup returned nil — no primary interface detected"
                    )
                } else {
                    logger.info(
                        "NetworkInterfaceManager: primary interface resolved to \(result ?? "", privacy: .public)"
                    )
                }
                lastLookupSucceeded = succeeded
            }
            primaryInterface = result
            lastCheckedAt = now
        }
        return primaryInterface
    }

    /// Real SCDynamicStore lookup (nonisolated static, no actor state).
    private nonisolated static func scDynamicStoreLookup() -> String? {
        // Create/CopyValue return owned (+1) references. The Swift imports are ARC-managed
        // (CFRelease is unavailable for them), so release promptly by nil-ing the store right
        // after the copy and scoping the value's last use, instead of holding both to return.
        var storeRef = SCDynamicStoreCreate(
            nil,
            "com.elegracer.monitor-z.find-current-interface" as CFString,
            nil,
            nil
        )
        guard let store = storeRef else { return nil }
        let global = SCDynamicStoreCopyValue(
            store,
            "State:/Network/Global/IPv4" as CFString
        )
        storeRef = nil
        guard let global else { return nil }
        let result = (global as? NSDictionary)?.value(forKey: "PrimaryInterface") as? String
        return result
    }
}

/// Protocol for testability.
protocol NetworkInterfaceProviding: Sendable {
    func getPrimaryInterface() async -> String?
}

extension NetworkInterfaceManager: NetworkInterfaceProviding {}
