import Foundation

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
        defaults.set(VolumeMath.clamp(volume, maxVolume: maxVolume), forKey: keyPrefix + targetID)
    }

    /// Drops stored volumes for targets that are no longer present, so the defaults
    /// domain does not accumulate one key per app/tab ever seen. When `preserveBrowserTabs`
    /// is set (browser scan excluded/partial/failed), browser-tab preferences are kept even
    /// though no tabs are active in this refresh.
    func prune(activeTargetIDs: Set<String>, preserveBrowserTabs: Bool = false) {
        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix(keyPrefix) {
            let targetID = String(key.dropFirst(keyPrefix.count))
            if preserveBrowserTabs, targetID.contains(":window:") { continue }
            if !activeTargetIDs.contains(targetID) {
                defaults.removeObject(forKey: key)
            }
        }
    }
}
