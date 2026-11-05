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

        fx.store.setVolume(1.5, for: "app:com.test")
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

    @Test("setVolume clamps to ProcessVolumeEngine.maxVolume by default")
    func defaultClampToProcessMax() {
        let fx = makeFixture()
        defer { fx.cleanup() }

        fx.store.setVolume(5.0, for: "app:com.test")
        let loaded = fx.store.volume(for: "app:com.test", maxVolume: ProcessVolumeEngine.maxVolume)
        #expect(loaded == ProcessVolumeEngine.maxVolume)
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

        // Store at process max (2.0), then read back with a stricter max (1.0)
        fx.store.setVolume(2.0, for: "app:com.test")
        let loaded = fx.store.volume(for: "app:com.test", maxVolume: 1.0)
        #expect(loaded == 1.0)
    }
}
