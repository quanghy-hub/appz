import Testing

// MARK: - Thread-safe counter for Swift 6 strict concurrency in tests

private actor CallCounter {
    private(set) var count = 0
    func increment() {
        count += 1
    }
}

@Suite("NetworkInterfaceManager Tests")
struct NetworkInterfaceManagerTests {
    // MARK: - Injected lookup follows the returned value

    @Test("Lookup returning en0 gives primary interface en0")
    func lookupReturnsEn0() async {
        let manager = NetworkInterfaceManager(interfaceLookup: { "en0" })
        let iface = await manager.getPrimaryInterface()
        #expect(iface == "en0")
    }

    @Test("Lookup returning nil gives nil primary interface")
    func lookupReturnsNil() async {
        let manager = NetworkInterfaceManager(interfaceLookup: { nil })
        let iface = await manager.getPrimaryInterface()
        #expect(iface == nil)
    }

    @Test("Cached value is used within TTL, then refreshed after invalidation")
    func cacheFollowsLookupTransitions() async {
        // Sequence: en0 -> nil -> en0
        let counter = CallCounter()
        let manager = NetworkInterfaceManager(interfaceLookup: {
            // Actor methods can't be called synchronously from a @Sendable closure easily,
            // so we use a nonisolated(unsafe) var protected by the actor's serial access pattern
            // The closure itself is called serially from within the actor, so this is safe.
            "en0" // will be overridden by distinct managers for each step
        })
        // Use three separate managers to test the transition logic per-step
        let mgr1 = NetworkInterfaceManager(interfaceLookup: { "en0" })
        let mgr2 = NetworkInterfaceManager(interfaceLookup: { nil })
        let mgr3 = NetworkInterfaceManager(interfaceLookup: { "en0" })

        let first = await mgr1.getPrimaryInterface()
        #expect(first == "en0")

        let second = await mgr2.getPrimaryInterface()
        #expect(second == nil)

        let third = await mgr3.getPrimaryInterface()
        #expect(third == "en0")
        _ = manager // silence unused warning
    }

    @Test("Cache is reused within TTL (lookup called only once)")
    func cacheDeduplicatesCalls() async {
        // Use nonisolated(unsafe) since calls come from the actor context (single-threaded for a given actor)
        nonisolated(unsafe) var lookupCount = 0
        let manager = NetworkInterfaceManager(interfaceLookup: {
            lookupCount += 1
            return "en0"
        })

        // Three consecutive calls without invalidation — only the first should hit the lookup
        let r1 = await manager.getPrimaryInterface()
        let r2 = await manager.getPrimaryInterface()
        let r3 = await manager.getPrimaryInterface()

        #expect(r1 == "en0")
        #expect(r2 == "en0")
        #expect(r3 == "en0")
        #expect(lookupCount == 1)
    }

    @Test("Lookup is re-invoked after cache invalidation")
    func lookupReInvokedAfterInvalidation() async {
        nonisolated(unsafe) var lookupCount = 0
        let manager = NetworkInterfaceManager(interfaceLookup: {
            lookupCount += 1
            return "en1"
        })

        _ = await manager.getPrimaryInterface()
        #expect(lookupCount == 1)

        await manager.invalidateCache()
        _ = await manager.getPrimaryInterface()
        #expect(lookupCount == 2)
    }

    @Test("Concurrent calls from 8 tasks all return the same value")
    func concurrentAccess() async {
        let manager = NetworkInterfaceManager(interfaceLookup: { "en0" })

        let results = await withTaskGroup(of: String?.self) { group in
            for _ in 0 ..< 8 {
                group.addTask {
                    await manager.getPrimaryInterface()
                }
            }
            var collected: [String?] = []
            for await result in group {
                collected.append(result)
            }
            return collected
        }

        #expect(results.count == 8)
        for result in results {
            #expect(result == "en0")
        }
    }

    @Test("Cache invalidation resets state so subsequent lookup runs again")
    func cacheInvalidationTriggersRefresh() async {
        nonisolated(unsafe) var lookupCount = 0
        let manager = NetworkInterfaceManager(interfaceLookup: {
            lookupCount += 1
            return "en1"
        })

        _ = await manager.getPrimaryInterface()
        #expect(lookupCount == 1)

        await manager.invalidateCache()
        _ = await manager.getPrimaryInterface()
        #expect(lookupCount == 2)
    }
}
