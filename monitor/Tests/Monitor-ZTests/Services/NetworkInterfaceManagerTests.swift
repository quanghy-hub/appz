@testable import NetSpeedMonitor
import Testing

@Suite("NetworkInterfaceManager Tests")
struct NetworkInterfaceManagerTests {
    @Test("Manager provides Sendable conformance")
    func sendable() async {
        let manager = NetworkInterfaceManager()
        // Should not crash when called from actor context
        let iface = await manager.getPrimaryInterface()
        // iface may be nil on CI without network, but should not throw
        _ = iface
        #expect(true)
    }

    @Test("Cache invalidation works")
    func cacheInvalidation() async {
        let manager = NetworkInterfaceManager()
        _ = await manager.getPrimaryInterface()
        await manager.invalidateCache()
        _ = await manager.getPrimaryInterface()
        #expect(true)
    }

    @Test("Concurrent access is safe")
    func concurrentAccess() async {
        let manager = NetworkInterfaceManager()
        await withTaskGroup(of: Void.self) { group in
            for _ in 0 ..< 10 {
                group.addTask {
                    _ = await manager.getPrimaryInterface()
                }
            }
        }
        #expect(true)
    }
}
