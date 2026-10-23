import Foundation

@MainActor
final class UsageStore {
    private static let key = "seek.usage"

    private let defaults: UserDefaults
    private(set) var counts: [String: Int]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.counts = defaults.dictionary(forKey: Self.key) as? [String: Int] ?? [:]
    }

    func recordLaunch(_ entry: AppEntry) {
        counts[entry.id, default: 0] += 1
        defaults.set(counts, forKey: Self.key)
    }
}
