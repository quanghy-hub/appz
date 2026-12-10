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
    }

    public static func rank(query: String, entries: [AppEntry], usage: [String: Int], limit: Int = 8) -> [AppEntry] {
        let needle = normalize(query.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !needle.isEmpty, limit > 0 else { return [] }

        let scored: [Scored] = entries.compactMap { entry in
            let base = max(score(needle, normalize(entry.name)), score(needle, normalize(entry.fileName)))
            guard base > 0 else { return nil }
            return Scored(entry: entry, score: base + min(usage[entry.id] ?? 0, usageCap) * usageWeight)
        }

        return scored
            .sorted { lhs, rhs in
                if lhs.score != rhs.score {
                    return lhs.score > rhs.score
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
