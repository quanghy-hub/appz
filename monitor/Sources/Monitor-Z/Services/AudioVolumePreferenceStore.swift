import Foundation

/// Persists per-target mixer volumes.
///
/// The persisted value is always clamped to the range the mixer UI exposes for that target
/// (`maxVolume`), and legacy out-of-range values are ignored on read instead of being surfaced
/// to the UI (the old default allowed 2.0 for targets whose slider caps at 1.0).
/// Persists per-target mixer volumes.
///
/// `Sendable` is *checked* for the class itself (no `@unchecked`): every stored property is immutable, so
/// instances can be shared across actors (catalog + engine) without a lock. `UserDefaults` is documented as
/// thread-safe but Foundation does not declare it `Sendable`, so the single reference is marked
/// `nonisolated(unsafe)` — that is the whole unsafe surface, and it is read-only. Concurrent access is
/// covered by the 100+ parallel set/read test in `AudioVolumePreferenceStoreTests`.
final class AudioVolumePreferenceStore: Sendable {
    /// Default cap for a single target: the mixer volume track for browser tabs is 0...1.
    static let maxVisibleVolume = 1.0

    /// `UserDefaults` is thread-safe by contract but not annotated `Sendable` by Foundation; the reference is
    /// immutable, so this is the only (documented) unchecked assumption in the type.
    private nonisolated(unsafe) let defaults: UserDefaults
    private let keyPrefix = "AudioMixer.Volume."

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func volume(for targetID: String, maxVolume: Double = maxVisibleVolume) -> Double {
        let key = keyPrefix + targetID
        guard defaults.object(forKey: key) != nil else { return 1.0 }
        let stored = defaults.double(forKey: key)
        // Ignore (and drop) values the UI cannot represent: they come from an older, wider range.
        guard stored.isFinite, stored >= 0, stored <= maxVolume else {
            defaults.removeObject(forKey: key)
            return 1.0
        }
        return stored
    }

    func setVolume(_ volume: Double, for targetID: String, maxVolume: Double = maxVisibleVolume) {
        defaults.set(clamp(volume, maxVolume: maxVolume), forKey: keyPrefix + targetID)
    }

    private func clamp(_ value: Double, maxVolume: Double) -> Double {
        guard value.isFinite else { return 1 }
        return min(max(value, 0), maxVolume)
    }
}
