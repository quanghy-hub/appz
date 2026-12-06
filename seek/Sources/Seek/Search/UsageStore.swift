import Foundation

@MainActor
final class UsageStore {
    /// Hard cap on stored entries so a truncated folder scan cannot grow the dictionary forever.
    static let maxEntries = 5000
    /// How long an entry under a currently missing root survives before it is pruned.
    static let pruneGrace: TimeInterval = 7 * 24 * 3600

    private let key: String
    let defaults: UserDefaults
    private(set) var counts: [String: Int]
    /// Last time each entry was seen (launch). Used to cap and to gate pruning under
    /// temporarily unmounted roots; persisted next to the counts.
    private(set) var lastUsed: [String: Date]
    private let now: () -> Date
    private let entryLimit: Int

    init(
        defaults: UserDefaults = .standard,
        key: String = "seek.usage",
        now: @escaping () -> Date = { Date() },
        entryLimit: Int = UsageStore.maxEntries
    ) {
        self.defaults = defaults
        self.key = key
        self.now = now
        self.entryLimit = entryLimit
        let loadedCounts = defaults.dictionary(forKey: key) as? [String: Int] ?? [:]
        counts = loadedCounts
        let stored = defaults.dictionary(forKey: key + ".lastUsed") as? [String: Double] ?? [:]
        var stamps: [String: Date] = [:]
        for (id, interval) in stored where loadedCounts[id] != nil {
            stamps[id] = Date(timeIntervalSince1970: interval)
        }
        lastUsed = stamps
    }

    func recordLaunch(_ entry: AppEntry) {
        counts[entry.id, default: 0] += 1
        lastUsed[entry.id] = now()
        capOverflow(limit: entryLimit)
        persist()
    }

    /// Removes usage data for entries that are no longer present.
    ///
    /// - Parameters:
    ///   - keeping: The set of IDs returned by the most recent non-empty scan.
    ///   - roots: Roots covered by that scan. An entry whose enclosing root is missing right
    ///     now (unmounted volume) is kept until it is older than `grace`, so plugging a drive
    ///     back in does not lose its usage history. An empty list prunes every stale entry.
    ///   - grace: Age after which an entry under a missing root is pruned anyway.
    ///   - fileExists: Injectable existence check (tests).
    func prune(
        keeping liveIDs: Set<String>,
        roots: [URL] = [],
        grace: TimeInterval = UsageStore.pruneGrace,
        fileExists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }
    ) {
        let stale = counts.keys.filter { !liveIDs.contains($0) }
        guard !stale.isEmpty else { return }

        var changed = false
        for id in stale where shouldPrune(id, roots: roots, grace: grace, fileExists: fileExists) {
            counts[id] = nil
            lastUsed[id] = nil
            changed = true
        }
        if changed {
            persist()
        }
    }

    private func shouldPrune(
        _ id: String,
        roots: [URL],
        grace: TimeInterval,
        fileExists: (String) -> Bool
    ) -> Bool {
        guard let root = enclosingRoot(of: id, roots: roots) else { return true }
        if fileExists(root.path) {
            // Root is mounted: the entry really is gone (the scan would have seen it).
            return true
        }
        // Root is missing (unmounted volume): keep the entry until the grace period expires.
        let age = now().timeIntervalSince(lastUsed[id] ?? .distantPast)
        return age > grace
    }

    private func enclosingRoot(of id: String, roots: [URL]) -> URL? {
        var best: URL?
        for root in roots {
            let path = root.path
            guard path == id || id.hasPrefix(path.hasSuffix("/") ? path : path + "/") else { continue }
            if let current = best, current.path.count >= path.count {
                continue
            }
            best = root
        }
        return best
    }

    private func capOverflow(limit: Int) {
        guard counts.count > limit else { return }
        let kept = counts.sorted { lhs, rhs in
            if lhs.value != rhs.value {
                return lhs.value > rhs.value
            }
            let ld = lastUsed[lhs.key] ?? .distantPast
            let rd = lastUsed[rhs.key] ?? .distantPast
            if ld != rd {
                return ld > rd
            }
            return lhs.key < rhs.key
        }
        .prefix(limit)
        .map(\.key)
        let ids = Set(kept)
        counts = counts.filter { ids.contains($0.key) }
        lastUsed = lastUsed.filter { ids.contains($0.key) }
    }

    private func persist() {
        defaults.set(counts, forKey: key)
        defaults.set(lastUsed.mapValues(\.timeIntervalSince1970), forKey: key + ".lastUsed")
    }
}
