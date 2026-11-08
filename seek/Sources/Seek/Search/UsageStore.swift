import Foundation

@MainActor
final class UsageStore {
    private let key: String
    let defaults: UserDefaults
    private(set) var counts: [String: Int]

    init(defaults: UserDefaults = .standard, key: String = "seek.usage") {
        self.defaults = defaults
        self.key = key
        counts = defaults.dictionary(forKey: key) as? [String: Int] ?? [:]
    }

    func recordLaunch(_ entry: AppEntry) {
        counts[entry.id, default: 0] += 1
        defaults.set(counts, forKey: key)
    }

    /// Removes usage data for entries that are no longer present.
    /// - Parameter keeping: The set of IDs returned by the most recent non-empty scan.
    func prune(keeping liveIDs: Set<String>) {
        let before = counts.count
        counts = counts.filter { liveIDs.contains($0.key) }
        if counts.count != before {
            defaults.set(counts, forKey: key)
        }
    }
}
