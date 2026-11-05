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

    @Test("Eviction: cache is cleared when maxSize is reached")
    func eviction() {
        var callCount = 0
        let img = makeImage()
        let cache = AppIconCache(maxSize: 2, loader: { _, _ in
            callCount += 1
            return img
        })

        // Fill to max
        _ = cache.icon(processID: 1, bundleIdentifier: nil)
        _ = cache.icon(processID: 2, bundleIdentifier: nil)
        #expect(callCount == 2)

        // This should trigger eviction (count == maxSize when inserting key 3)
        _ = cache.icon(processID: 3, bundleIdentifier: nil)
        #expect(callCount == 3)

        // Now key 1 and 2 were evicted; asking again should call loader
        _ = cache.icon(processID: 1, bundleIdentifier: nil)
        #expect(callCount == 4, "Key 1 should be a miss after eviction")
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
