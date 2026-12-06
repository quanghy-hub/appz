import Foundation
import Testing

@Suite("AudioVolumePreferenceStore Tests")
struct AudioVolumePreferenceStoreTests {
    private struct Fixture {
        let store: AudioVolumePreferenceStore
        let defaults: UserDefaults
        let suiteName: String

        func cleanup() {
            defaults.removePersistentDomain(forName: suiteName)
        }
    }

    private func makeFixture() -> Fixture {
        let suiteName = "test-avps-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        let store = AudioVolumePreferenceStore(defaults: defaults)
        return Fixture(store: store, defaults: defaults, suiteName: suiteName)
    }

    // MARK: - Save/Load round trip

    @Test("Save and load round-trip for app target")
    func saveLoadRoundTrip() {
        let fx = makeFixture()
        defer { fx.cleanup() }

        // App targets expose up to ProcessVolumeEngine.maxVolume in the mixer, so persist with that cap.
        fx.store.setVolume(1.5, for: "app:com.test", maxVolume: ProcessVolumeEngine.maxVolume)
        let loaded = fx.store.volume(for: "app:com.test", maxVolume: ProcessVolumeEngine.maxVolume)
        #expect(loaded == 1.5)
    }

    @Test("Missing key returns 1.0 default")
    func missingKeyReturnsDefault() {
        let fx = makeFixture()
        defer { fx.cleanup() }

        let loaded = fx.store.volume(for: "app:com.nonexistent", maxVolume: 2.0)
        #expect(loaded == 1.0)
    }

    @Test("Per-app key vs browser-tab key are independent")
    func appKeyVsBrowserTabKey() {
        let fx = makeFixture()
        defer { fx.cleanup() }

        fx.store.setVolume(0.8, for: "app:com.spotify")
        fx.store.setVolume(0.4, for: "browserTab:Safari:1:0")
        #expect(fx.store.volume(for: "app:com.spotify", maxVolume: 2.0) == 0.8)
        #expect(fx.store.volume(for: "browserTab:Safari:1:0", maxVolume: 1.0) == 0.4)
    }

    // MARK: - Clamp with maxVolume

    @Test("Default cap matches the mixer UI range (1.0), not the engine max (2.0)")
    func defaultClampToVisibleMax() {
        let fx = makeFixture()
        defer { fx.cleanup() }

        fx.store.setVolume(5.0, for: "app:com.test")
        let loaded = fx.store.volume(for: "app:com.test", maxVolume: ProcessVolumeEngine.maxVolume)
        #expect(loaded == AudioVolumePreferenceStore.maxVisibleVolume)
        #expect(loaded == 1.0)
    }

    @Test("Legacy out-of-range stored value is ignored and dropped instead of surfacing to the UI")
    func legacyOutOfRangeValueIgnored() {
        let fx = makeFixture()
        defer { fx.cleanup() }

        // Simulate a preference written by an older build that allowed 2.0 for a 0...1 target.
        fx.defaults.set(2.0, forKey: "AudioMixer.Volume.browserTab:Chrome:1:0")

        let loaded = fx.store.volume(for: "browserTab:Chrome:1:0", maxVolume: 1.0)
        #expect(loaded == 1.0, "An out-of-range value must fall back to the neutral default")
        #expect(
            fx.defaults.object(forKey: "AudioMixer.Volume.browserTab:Chrome:1:0") == nil,
            "The unusable value should be migrated away, not kept"
        )
    }

    @Test("setVolume with maxVolume:1.0 clamps browser tab volume to 1.0")
    func clampBrowserTabMax() {
        let fx = makeFixture()
        defer { fx.cleanup() }

        fx.store.setVolume(1.8, for: "browserTab:Chrome:1:0", maxVolume: 1.0)
        let loaded = fx.store.volume(for: "browserTab:Chrome:1:0", maxVolume: 1.0)
        #expect(loaded == 1.0)
    }

    @Test("setVolume clamps negative to 0")
    func clampNegative() {
        let fx = makeFixture()
        defer { fx.cleanup() }

        fx.store.setVolume(-0.5, for: "app:com.test")
        let loaded = fx.store.volume(for: "app:com.test", maxVolume: 2.0)
        #expect(loaded == 0.0)
    }

    @Test("setVolume with custom max clamps value above that max")
    func customMaxClamp() {
        let fx = makeFixture()
        defer { fx.cleanup() }

        fx.store.setVolume(3.0, for: "app:com.test", maxVolume: 1.5)
        let loaded = fx.store.volume(for: "app:com.test", maxVolume: 1.5)
        #expect(loaded == 1.5)
    }

    // MARK: - NaN / Inf handling

    @Test("setVolume with NaN stores 1.0 (non-finite guard)")
    func nanStoresSafeDefault() {
        let fx = makeFixture()
        defer { fx.cleanup() }

        fx.store.setVolume(.nan, for: "app:com.test")
        let loaded = fx.store.volume(for: "app:com.test", maxVolume: 2.0)
        #expect(loaded == 1.0)
    }

    @Test("setVolume with positive infinity stores 1.0 (non-finite guard)")
    func infinityStoresSafeDefault() {
        let fx = makeFixture()
        defer { fx.cleanup() }

        fx.store.setVolume(.infinity, for: "app:com.test")
        let loaded = fx.store.volume(for: "app:com.test", maxVolume: 2.0)
        #expect(loaded == 1.0)
    }

    @Test("setVolume with negative infinity stores 1.0 (non-finite guard)")
    func negativeInfinityStoresSafeDefault() {
        let fx = makeFixture()
        defer { fx.cleanup() }

        fx.store.setVolume(-.infinity, for: "app:com.test")
        let loaded = fx.store.volume(for: "app:com.test", maxVolume: 2.0)
        #expect(loaded == 1.0)
    }

    @Test("volume() clamps loaded value to provided maxVolume")
    func loadClampToMax() {
        let fx = makeFixture()
        defer { fx.cleanup() }

        // Write a value the writer would have clamped but the reader must still reject.
        fx.defaults.set(2.0, forKey: "AudioMixer.Volume.app:com.test")
        let loaded = fx.store.volume(for: "app:com.test", maxVolume: 1.0)
        #expect(loaded == 1.0)
    }

    // MARK: - Concurrency (the store is shared by the catalog and the engine)

    @Test("100 parallel writes to distinct keys all persist", .timeLimit(.minutes(1)))
    func concurrentWritesToDistinctKeys() async {
        let fx = makeFixture()
        defer { fx.cleanup() }
        let store = fx.store

        await withTaskGroup(of: Void.self) { group in
            for index in 0 ..< 100 {
                group.addTask {
                    store.setVolume(Double(index) / 100, for: "app:com.test.\(index)")
                }
            }
        }

        for index in 0 ..< 100 {
            #expect(store.volume(for: "app:com.test.\(index)") == Double(index) / 100)
        }
    }

    @Test("100 parallel readers and writers of one key never return an out-of-range value", .timeLimit(.minutes(1)))
    func concurrentReadWriteOnSameKey() async {
        let fx = makeFixture()
        defer { fx.cleanup() }
        let store = fx.store

        await withTaskGroup(of: Double.self) { group in
            for index in 0 ..< 100 {
                group.addTask {
                    store.setVolume(Double(index) / 100, for: "browserTab:Safari:1:1")
                    return store.volume(for: "browserTab:Safari:1:1", maxVolume: 1.0)
                }
            }
            for await value in group {
                #expect(value >= 0 && value <= 1.0, "The reader must never observe an out-of-range value")
            }
        }
    }
}
