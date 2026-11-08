import Foundation

enum FolderMatcher {
    /// Maximum usage count considered (mirrors AppMatcher.usageCap).
    static let usageCap = AppMatcher.usageCap
    /// Points added per use (mirrors AppMatcher.usageWeight).
    static let usageWeight = AppMatcher.usageWeight

    private struct Scored {
        let entry: FolderEntry
        let score: Int
    }

    /// Rank `entries` against `query`.
    ///
    /// - When `query` contains "/"  → match against `entry.displayPath(home:)`.
    /// - Otherwise                   → match against `entry.name`.
    /// - Empty `query` returns `[]`.
    /// - Ties: shorter path first, then alphabetical.
    static func rank(
        query: String,
        entries: [FolderEntry],
        usage: [String: Int],
        home: String,
        limit: Int = 8
    ) -> [FolderEntry] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, limit > 0 else { return [] }

        let needle = AppMatcher.normalize(trimmed)
        let matchAgainstPath = trimmed.contains("/")

        let scored: [Scored] = entries.compactMap { entry in
            let target = matchAgainstPath
                ? AppMatcher.normalize(entry.displayPath(home: home))
                : AppMatcher.normalize(entry.name)
            let base = score(needle, target)
            guard base > 0 else { return nil }
            let usageBonus = min(usage[entry.id] ?? 0, usageCap) * usageWeight
            return Scored(entry: entry, score: base + usageBonus)
        }

        return scored
            .sorted { lhs, rhs in
                if lhs.score != rhs.score {
                    return lhs.score > rhs.score
                }
                let lp = lhs.entry.url.path
                let rp = rhs.entry.url.path
                if lp.count != rp.count {
                    return lp.count < rp.count
                }
                return lp.localizedCaseInsensitiveCompare(rp) == .orderedAscending
            }
            .prefix(limit)
            .map(\.entry)
    }

    // MARK: - Private scoring (mirrors AppMatcher's tiers exactly)

    private static func score(_ needle: String, _ text: String) -> Int {
        if text == needle {
            return 1000
        }
        if text.hasPrefix(needle) {
            return 800
        }

        let words = text.split { $0 == " " || $0 == "-" || $0 == "_" || $0 == "." }
        let initials = String(words.compactMap(\.first))
        if initials.hasPrefix(needle) {
            return 600
        }
        if words.contains(where: { $0.hasPrefix(needle) }) {
            return 500
        }
        if text.contains(needle) {
            return 300
        }
        return isSubsequence(needle, of: text) ? 100 : 0
    }

    private static func isSubsequence(_ needle: String, of text: String) -> Bool {
        var index = needle.startIndex
        for character in text {
            guard index < needle.endIndex else { break }
            if needle[index] == character {
                index = needle.index(after: index)
            }
        }
        return index == needle.endIndex
    }
}
