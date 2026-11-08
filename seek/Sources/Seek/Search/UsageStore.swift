import Foundation

@MainActor
final class UsageStore {
    private static let key = "seek.usage"

    private let defaults: UserDefaults
    private(set) var counts: [String: Int]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        counts = defaults.dictionary(forKey: Self.key) as? [String: Int] ?? [:]
    }

    func recordLaunch(_ entry: AppEntry) {
        counts[entry.id, default: 0] += 1
        defaults.set(counts, forKey: Self.key)
    }

    /// Removes usage data for apps that are no longer installed.
    /// - Parameter keeping: The set of app IDs returned by the most recent non-empty scan.
    func prune(keeping liveIDs: Set<String>) {
        let before = counts.count
        counts = counts.filter { liveIDs.contains($0.key) }
        if counts.count != before {
            defaults.set(counts, forKey: Self.key)
        }
    }
}
