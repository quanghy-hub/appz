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
    /// - When `query` contains "/"  → match against `entry.displayPath(home:)`.
    /// - Otherwise                   → match against `entry.name`.
    /// - Empty `query` returns `[]`.
    /// - Ties: shorter path first, then alphabetical.
    public static func rank(
        query: String,
        entries: [FolderEntry],
        usage: [String: Int],
        home: String,
        limit: Int = 8
    ) -> [FolderEntry] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, limit > 0 else { return [] }

        let needle = AppMatcher.normalize(trimmed)
        let needleHasWordSeparator = needle.contains(where: isWordSeparator)
        let matchAgainstPath = trimmed.contains("/")

        var top: [Scored] = []
        top.reserveCapacity(limit + 1)

        if matchAgainstPath {
            let normalizedHome = AppMatcher.normalize(home)
            let normalizedHomePrefix = normalizedHome + "/"

            for entry in entries {
                let target: String = if entry.normalizedPath == normalizedHome {
                    "~"
                } else if entry.normalizedPath.hasPrefix(normalizedHomePrefix) {
                    "~" + entry.normalizedPath.dropFirst(normalizedHome.count)
                } else {
                    entry.normalizedPath
                }

                let words = target.split { isWordSeparator($0) }
                let initials = String(words.compactMap(\.first))
                let base = score(
                    needle: needle,
                    needleHasWordSeparator: needleHasWordSeparator,
                    text: target,
                    initials: initials
                )
                guard base > 0 else { continue }
                let usageBonus = usage.isEmpty ? 0 : min(usage[entry.id] ?? 0, usageCap) * usageWeight
                consider(Scored(entry: entry, score: base + usageBonus), into: &top, limit: limit)
            }
        } else {
            for entry in entries {
                let base = score(
                    needle: needle,
                    needleHasWordSeparator: needleHasWordSeparator,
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

    // MARK: - Private scoring (mirrors AppMatcher's tiers exactly)

    @inline(__always)
    private static func isWordSeparator(_ c: Character) -> Bool {
        c == " " || c == "-" || c == "_" || c == "."
    }

    @inline(__always)
    private static func anySubsequentWordHasPrefix(_ needle: String, in text: String) -> Bool {
        var atWordBoundary = false
        var index = text.startIndex
        while index < text.endIndex {
            let ch = text[index]
            if isWordSeparator(ch) {
                atWordBoundary = true
                index = text.index(after: index)
            } else {
                if atWordBoundary {
                    if text[index...].hasPrefix(needle) {
                        return true
                    }
                    atWordBoundary = false
                }
                index = text.index(after: index)
            }
        }
        return false
    }

    @inline(__always)
    private static func score(
        needle: String,
        needleHasWordSeparator: Bool,
        text: String,
        initials: String
    ) -> Int {
        if text == needle {
            return 1000
        }
        if text.hasPrefix(needle) {
            return 800
        }
        if initials.hasPrefix(needle) {
            return 600
        }
        if !needleHasWordSeparator, anySubsequentWordHasPrefix(needle, in: text) {
            return 500
        }
        if text.contains(needle) {
            return 300
        }
        return isSubsequence(needle, of: text) ? 100 : 0
    }

    @inline(__always)
    private static func isSubsequence(_ needle: String, of text: String) -> Bool {
        guard needle.count <= text.count, !needle.isEmpty else { return false }
        var needleIndex = needle.startIndex
        let needleEnd = needle.endIndex
        var targetChar = needle[needleIndex]
        for character in text {
            guard character == targetChar else { continue }
            needleIndex = needle.index(after: needleIndex)
            if needleIndex == needleEnd {
                return true
            }
            targetChar = needle[needleIndex]
        }
        return false
    }
}
