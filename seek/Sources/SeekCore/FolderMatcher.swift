import Foundation

public enum FolderMatcher {
    /// Maximum usage count considered (mirrors AppMatcher.usageCap).
    public static let usageCap = AppMatcher.usageCap
    /// Points added per use (mirrors AppMatcher.usageWeight).
    public static let usageWeight = AppMatcher.usageWeight

    private struct Scored {
        let entry: FolderEntry
        let score: Int
        /// Precomputed once per candidate: `entry.url.path` is read inside the comparator
        /// (twice per comparison) and `localizedCaseInsensitiveCompare` needs the string.
        let path: String
        let pathLength: Int

        init(entry: FolderEntry, score: Int) {
            let path = entry.url.path
            self.entry = entry
            self.score = score
            self.path = path
            pathLength = path.count
        }
    }

    /// Rank `entries` against `query`.
    ///
    /// - When `query` contains "/"  → match against the home-abbreviated normalized path.
    /// - Otherwise                   → match against `entry.name` (precomputed fields).
    /// - Empty `query` returns `[]`.
    /// - Ties: directories first, then shorter path, then alphabetical.
    public static func rank(
        query: String,
        entries: [FolderEntry],
        usage: [String: Int],
        home: String,
        limit: Int = SearchLimits.defaultRankLimit
    ) -> [FolderEntry] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, limit > 0 else { return [] }

        let needle = AppMatcher.normalize(trimmed)
        let matchAgainstPath = trimmed.contains("/")

        var top: [Scored] = []
        top.reserveCapacity(limit + 1)

        if matchAgainstPath {
            let normalizedHome = AppMatcher.normalize(home)

            for entry in entries {
                // Abbreviating after normalizing matches the old display-path behaviour:
                // `~` replaces the normalized home prefix.
                let target = AbbreviatedPath.abbreviatedPath(entry.normalizedPath, home: normalizedHome)
                // Non-home paths reuse the initials precomputed on the entry; abbreviated
                // paths differ in their first word (`~…`), so derive theirs from the target.
                let initials = target == entry.normalizedPath
                    ? entry.normalizedPathInitials
                    : SearchScoring.initials(of: target)
                let base = SearchScoring.score(needle: needle, text: target, initials: initials)
                guard base > 0 else { continue }
                let usageBonus = usage.isEmpty ? 0 : min(usage[entry.id] ?? 0, usageCap) * usageWeight
                consider(Scored(entry: entry, score: base + usageBonus), into: &top, limit: limit)
            }
        } else {
            for entry in entries {
                let base = SearchScoring.score(
                    needle: needle,
                    text: entry.normalizedName,
                    initials: entry.nameInitials
                )
                guard base > 0 else { continue }
                let usageBonus = usage.isEmpty ? 0 : min(usage[entry.id] ?? 0, usageCap) * usageWeight
                consider(Scored(entry: entry, score: base + usageBonus), into: &top, limit: limit)
            }
        }

        return top.map(\.entry)
    }

    // MARK: - Bounded Top-K Selection

    @inline(__always)
    private static func consider(
        _ candidate: Scored,
        into top: inout [Scored],
        limit: Int
    ) {
        if top.count < limit {
            insert(candidate, into: &top)
        } else {
            let worst = top[top.count - 1]
            if candidate.score > worst.score || (candidate.score == worst.score && isBetter(candidate, worst)) {
                insert(candidate, into: &top)
                top.removeLast()
            }
        }
    }

    @inline(__always)
    private static func insert(_ candidate: Scored, into top: inout [Scored]) {
        var low = 0
        var high = top.count
        while low < high {
            let mid = (low + high) / 2
            if isBetter(candidate, top[mid]) {
                high = mid
            } else {
                low = mid + 1
            }
        }
        top.insert(candidate, at: low)
    }

    @inline(__always)
    private static func isBetter(_ lhs: Scored, _ rhs: Scored) -> Bool {
        if lhs.score != rhs.score {
            return lhs.score > rhs.score
        }
        if lhs.entry.isDirectory != rhs.entry.isDirectory {
            return lhs.entry.isDirectory
        }
        if lhs.pathLength != rhs.pathLength {
            return lhs.pathLength < rhs.pathLength
        }
        guard lhs.path != rhs.path else { return false }
        return lhs.path.localizedCaseInsensitiveCompare(rhs.path) == .orderedAscending
    }
}
