import Foundation

public enum AppMatcher {
    /// Maximum usage count considered for ranking (beyond this, additional launches add no weight).
    public static let usageCap = 50
    /// Points added per launch, up to `usageCap`. A capped app gains 200 pts (50×4), which is
    /// less than a prefix-match bonus (800) but enough to surface a heavily used app above a
    /// weaker substring match (300) even when the usage is moderate.
    public static let usageWeight = 4

    private struct Scored {
        let entry: AppEntry
        let score: Int
        let lastUsed: Date
    }

    public static func rank(
        query: String,
        entries: [AppEntry],
        usage: [String: Int],
        lastUsed: [String: Date] = [:],
        limit: Int = SearchLimits.defaultRankLimit
    ) -> [AppEntry] {
        let needle = normalize(query.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !needle.isEmpty, limit > 0 else { return [] }

        let scored: [Scored] = entries.compactMap { entry in
            let base = max(score(needle, normalize(entry.name)), score(needle, normalize(entry.fileName)))
            guard base > 0 else { return nil }
            // Usage may be keyed by bundleID (`id`) or, for bundleID-less entries, by path.
            let count = max(usage[entry.id] ?? 0, usage[entry.url.path] ?? 0)
            let used = lastUsed[entry.id] ?? lastUsed[entry.url.path] ?? .distantPast
            return Scored(entry: entry, score: base + min(count, usageCap) * usageWeight, lastUsed: used)
        }

        return scored
            .sorted { lhs, rhs in
                if lhs.score != rhs.score {
                    return lhs.score > rhs.score
                }
                if lhs.lastUsed != rhs.lastUsed {
                    return lhs.lastUsed > rhs.lastUsed
                }
                if lhs.entry.name.count != rhs.entry.name.count {
                    return lhs.entry.name.count < rhs.entry.name.count
                }
                return lhs.entry.name.localizedCaseInsensitiveCompare(rhs.entry.name) == .orderedAscending
            }
            .prefix(limit)
            .map(\.entry)
    }

    public static func normalize(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .replacingOccurrences(of: "đ", with: "d")
            .replacingOccurrences(of: "Đ", with: "d")
    }

    private static func score(_ needle: String, _ text: String) -> Int {
        SearchScoring.score(needle: needle, text: text, initials: SearchScoring.initials(of: text))
    }
}
