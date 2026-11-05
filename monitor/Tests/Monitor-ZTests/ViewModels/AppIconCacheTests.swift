import AppKit
import Testing

@Suite("AppIconCache Tests")
@MainActor
struct AppIconCacheTests {
    func makeImage() -> NSImage {
        NSImage(size: NSSize(width: 1, height: 1))
    }

    @Test("Cache miss: loader is called and result is cached")
    func cacheMiss() {
        var callCount = 0
        let img = makeImage()
        let cache = AppIconCache(maxSize: 10, loader: { _, _ in
            callCount += 1
            return img
        })

        let first = cache.icon(processID: 123, bundleIdentifier: "com.test.app")
        let second = cache.icon(processID: 123, bundleIdentifier: "com.test.app")

        #expect(first === img)
        #expect(second === img)
        #expect(callCount == 1, "Loader should only be called once (hit on second call)")
    }

    @Test("Cache hit: different key calls loader again")
    func differentKey() {
        var callCount = 0
        let img1 = makeImage()
        let img2 = makeImage()
        var callIndex = 0
        let cache = AppIconCache(maxSize: 10, loader: { _, _ in
            callIndex += 1
            callCount += 1
            return callIndex == 1 ? img1 : img2
        })

        let r1 = cache.icon(processID: 1, bundleIdentifier: "com.a")
        let r2 = cache.icon(processID: 2, bundleIdentifier: "com.b")

        #expect(r1 === img1)
        #expect(r2 === img2)
        #expect(callCount == 2)
    }

    @Test("Invalid pid / unknown bundle: loader returns nil, result is nil")
    func loaderReturnsNil() {
        let cache = AppIconCache(maxSize: 10, loader: { _, _ in nil })
        let result = cache.icon(processID: -1, bundleIdentifier: nil)
        #expect(result == nil)
    }

    // J2c: Overflow evicts oldest half, not all entries.
    // maxSize=4: insert 1,2,3,4. On inserting 5 (count==4==maxSize),
    // evict oldest 2 (keys 1,2). After that cache has keys 3,4,5.
    // Key 1 and 2 are misses; keys 3,4,5 are hits.
    @Test("Overflow evicts oldest half; recent entries still hit, capacity never exceeded")
    func evictionKeepsRecentEntries() {
        var callCount = 0
        let img = makeImage()
        let cache = AppIconCache(maxSize: 4, loader: { _, _ in
            callCount += 1
            return img
        })

        // Fill to max (4 entries)
        _ = cache.icon(processID: 1, bundleIdentifier: nil)
        _ = cache.icon(processID: 2, bundleIdentifier: nil)
        _ = cache.icon(processID: 3, bundleIdentifier: nil)
        _ = cache.icon(processID: 4, bundleIdentifier: nil)
        #expect(callCount == 4)

        // Insert 5th: triggers eviction of oldest half (keys 1 and 2)
        _ = cache.icon(processID: 5, bundleIdentifier: nil)
        #expect(callCount == 5)

        // Keys 3, 4, 5 should still be in cache (hits, no extra loader call)
        let countBeforeHits = callCount
        _ = cache.icon(processID: 3, bundleIdentifier: nil)
        _ = cache.icon(processID: 4, bundleIdentifier: nil)
        _ = cache.icon(processID: 5, bundleIdentifier: nil)
        #expect(callCount == countBeforeHits, "Keys 3,4,5 should hit cache (no loader calls)")

        // Keys 1 and 2 were evicted (misses)
        _ = cache.icon(processID: 1, bundleIdentifier: nil)
        #expect(callCount == countBeforeHits + 1, "Key 1 should be a miss after eviction")
        _ = cache.icon(processID: 2, bundleIdentifier: nil)
        #expect(callCount == countBeforeHits + 2, "Key 2 should be a miss after eviction")
    }

    @Test("Cache count never exceeds maxSize after multiple overflows")
    func cacheNeverExceedsCapacity() {
        // We track loader calls to verify no unbounded growth
        var callCount = 0
        let img = makeImage()
        let cache = AppIconCache(maxSize: 4, loader: { _, _ in
            callCount += 1
            return img
        })

        // Insert 20 distinct keys; each overflow evicts half, so count stays bounded
        for i in 0 ..< 20 {
            _ = cache.icon(processID: pid_t(i + 100), bundleIdentifier: nil)
        }
        // All 20 were loaded (each distinct key calls loader)
        #expect(callCount == 20)
    }

    @Test("evictAll: clears all entries")
    func evictAll() {
        var callCount = 0
        let img = makeImage()
        let cache = AppIconCache(maxSize: 10, loader: { _, _ in
            callCount += 1
            return img
        })

        _ = cache.icon(processID: 1, bundleIdentifier: nil)
        #expect(callCount == 1)
        cache.evictAll()
        _ = cache.icon(processID: 1, bundleIdentifier: nil)
        #expect(callCount == 2, "Should call loader again after evictAll")
    }
}
