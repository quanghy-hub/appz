import Foundation
import Testing

// MARK: - Reference implementation of the rank algorithm

// Intentionally mirrors current `SearchScoring` tiers, including the `/` word separator
// and the all-tokens-matched tier below `contains` (both added deliberately: path queries
// like `~/proj/appz` now rank by token matches instead of falling through to subsequence).

private enum ReferenceFolderMatcher {
    private struct Scored {
        let entry: FolderEntry
        let score: Int
    }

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
                ? AppMatcher.normalize(AbbreviatedPath.abbreviatedPath(entry.url.path, home: home))
                : AppMatcher.normalize(entry.name)
            let base = score(needle, target)
            guard base > 0 else { return nil }
            let usageBonus = min(usage[entry.id] ?? 0, FolderMatcher.usageCap) * FolderMatcher.usageWeight
            return Scored(entry: entry, score: base + usageBonus)
        }

        return scored
            .sorted { lhs, rhs in
                if lhs.score != rhs.score {
                    return lhs.score > rhs.score
                }
                if lhs.entry.isDirectory != rhs.entry.isDirectory {
                    return lhs.entry.isDirectory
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

    private static func score(_ needle: String, _ text: String) -> Int {
        if text == needle {
            return 1000
        }
        if text.hasPrefix(needle) {
            return 800
        }

        let words = text.split { $0 == " " || $0 == "-" || $0 == "_" || $0 == "." || $0 == "/" }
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
        let tokens = needle.split { $0 == " " || $0 == "-" || $0 == "_" || $0 == "." || $0 == "/" }
        if tokens.count > 1, tokens.allSatisfy({ text.contains(String($0)) }) {
            return 200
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

// MARK: - Fast Path Tests

@Suite("FolderMatcher FastPath")
struct FolderMatcherFastPathTests {
    private let home = "/Users/huy"

    @Test func folderEntryPrecomputedFieldsForDoAn() {
        let url = URL(fileURLWithPath: "/Users/test/Đồ Án_final.PDF")
        let entry = FolderEntry(name: "Đồ Án_final.PDF", url: url, isDirectory: false)

        #expect(entry.normalizedName == "do an_final.pdf")
        #expect(entry.nameInitials == "dafp")
        #expect(entry.normalizedPath == "/users/test/do an_final.pdf")
    }

    @Test func parityWithReferenceRankOnGeneratedDataset() {
        let entries = Self.generateTestEntries()
        #expect(entries.count >= 2000)

        // Seed some usage
        var usage: [String: Int] = [:]
        for i in stride(from: 0, to: entries.count, by: 15) {
            usage[entries[i].id] = (i % 50) + 1
        }

        let queries = Self.testQueries
        #expect(queries.count >= 30)

        for query in queries {
            let expected = ReferenceFolderMatcher.rank(
                query: query,
                entries: entries,
                usage: usage,
                home: home,
                limit: 8
            )
            let actual = FolderMatcher.rank(
                query: query,
                entries: entries,
                usage: usage,
                home: home,
                limit: 8
            )

            #expect(
                actual.map(\.id) == expected.map(\.id),
                "Mismatch for query '\(query)': actual=\(actual.map(\.name)), expected=\(expected.map(\.name))"
            )
        }
    }

    private static func generateTestEntries() -> [FolderEntry] {
        let bases = [
            "Đồ Án Tốt Nghiệp", "Tài Liệu Học Tập", "Hóa Đơn Điện Tử", "Báo Cáo Tài Chính",
            "Ảnh Kỷ Niệm 2024", "Lập Trình Swift", "Thiết Kế Đồ Họa", "Ứng Dụng Di Động",
            "Đồng Hồ Thông Minh", "Điện Thoại Di Động", "Việt Nam Quê Hương", "Công Tác Phí",
            "README.md", "Package.swift", "project.yml", "Makefile",
            "Xcode.app", "FinalCut.app", "QuickTime Player.app", "AppzKit-framework",
            "my-awesome-project_v2.0", "build_log-final.txt", "data.backup.tar.gz",
            "node_modules_backup", "DerivedData_Seek", "test-suite_run.log", "config.default.json",
            "Archive_2025-01-01.zip", "report_Q4_draft.docx", "summary_presentation.key"
        ]
        let extensions = ["", ".pdf", ".txt", ".swift", ".png", ".jpg", ".json", ".zip", ".md", ".docx"]
        let rootDirs = [
            "/Users/huy/Documents", "/Users/huy/Projects", "/Users/huy/Downloads",
            "/Users/huy/Library/Caches", "/Applications", "/Library/Application Support", "/System/Library"
        ]

        var entries: [FolderEntry] = []
        entries.reserveCapacity(2500)
        var counter = 0
        for root in rootDirs {
            for base in bases {
                for ext in extensions {
                    counter += 1
                    let isDir = ext.isEmpty
                    let name = ext.isEmpty ? "\(base)_\(counter)" : "\(base)_\(counter)\(ext)"
                    let path = "\(root)/\(name)"
                    entries.append(FolderEntry(name: name, url: URL(fileURLWithPath: path), isDirectory: isDir))
                    if entries.count >= 2100 {
                        return entries
                    }
                }
            }
        }
        return entries
    }

    private static let testQueries = [
        // Name queries: single chars
        "d", "a", "t", "x", "r", "p", "m",
        // Name queries: prefixes
        "do", "tai", "bao", "app", "read", "proj", "pack", "make", "swift",
        // Name queries: word starts
        "an", "lieu", "cao", "kit", "final", "nghiep", "tap",
        // Name queries: initials
        "da", "tl", "bc", "ak", "tk", "ud", "dh", "vn",
        // Name queries: contains / subsequence
        "tot", "dien", "backup", "log", "tar", "draft", "key",
        // Path queries (with "/")
        "~/doc", "~/proj", "~/down", "~/lib",
        "users/huy/doc", "users/huy/proj",
        "applications/xcode", "system/lib",
        "~/doc/do", "~/proj/appz", "~/doc/tai", "~/proj/make",
        "doc/bao cao", "proj/swift"
    ]
}
