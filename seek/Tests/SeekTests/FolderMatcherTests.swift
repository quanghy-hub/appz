import Foundation
import Testing

// MARK: - Helpers

private func makeEntry(name: String, path: String) -> FolderEntry {
    FolderEntry(name: name, url: URL(fileURLWithPath: path))
}

@Suite("FolderMatcher")
struct FolderMatcherTests {
    private let home = "/Users/testuser"

    // MARK: Empty query

    @Test func emptyQueryReturnsEmpty() {
        let entries = [makeEntry(name: "foo", path: "/Users/testuser/foo")]
        #expect(FolderMatcher.rank(query: "", entries: entries, usage: [:], home: home).isEmpty)
    }

    @Test func whitespaceQueryReturnsEmpty() {
        let entries = [makeEntry(name: "foo", path: "/Users/testuser/foo")]
        #expect(FolderMatcher.rank(query: "  ", entries: entries, usage: [:], home: home).isEmpty)
    }

    // MARK: Basic ranking tiers

    @Test func exactNameMatchRanksFirst() {
        let entries = [
            makeEntry(name: "repo", path: "/Users/testuser/repo"),
            makeEntry(name: "repository", path: "/Users/testuser/repository")
        ]
        let result = FolderMatcher.rank(query: "repo", entries: entries, usage: [:], home: home)
        #expect(result.first?.name == "repo")
    }

    @Test func prefixMatchRanksAboveContains() {
        let entries = [
            makeEntry(name: "myrepo", path: "/Users/testuser/myrepo"),
            makeEntry(name: "repofoo", path: "/Users/testuser/repofoo")
        ]
        let result = FolderMatcher.rank(query: "repo", entries: entries, usage: [:], home: home)
        // "repofoo" has prefix match (800); "myrepo" has contains match (300)
        #expect(result.first?.name == "repofoo")
    }

    @Test func noMatchReturnsEmpty() {
        let entries = [makeEntry(name: "alpha", path: "/Users/testuser/alpha")]
        let result = FolderMatcher.rank(query: "zzz", entries: entries, usage: [:], home: home)
        #expect(result.isEmpty)
    }

    // MARK: Diacritics

    @Test func diacriticInsensitiveMatch() {
        let entries = [
            makeEntry(name: "Tài liệu", path: "/Users/testuser/Tài liệu"),
            makeEntry(name: "other", path: "/Users/testuser/other")
        ]
        let result = FolderMatcher.rank(query: "tai lieu", entries: entries, usage: [:], home: home)
        #expect(result.first?.name == "Tài liệu")
    }

    // MARK: Path needle

    @Test func slashInNeedleMatchesAgainstDisplayPath() {
        let entries = [
            makeEntry(name: "seek", path: "/Users/testuser/repo/appz/seek"),
            makeEntry(name: "appz", path: "/Users/testuser/repo/appz")
        ]
        // needle "appz/seek" → match against the home-abbreviated path "~/repo/appz/seek"
        let result = FolderMatcher.rank(query: "appz/seek", entries: entries, usage: [:], home: home)
        #expect(result.first?.name == "seek")
    }

    @Test func pathNeedleDoesNotMatchWhenAbsent() {
        let entries = [
            makeEntry(name: "other", path: "/Users/testuser/other")
        ]
        let result = FolderMatcher.rank(query: "repo/appz", entries: entries, usage: [:], home: home)
        #expect(result.isEmpty)
    }

    // MARK: Usage bonus

    @Test func usageBonusLiftsLowerTierEntry() {
        let entries = [
            makeEntry(name: "repofoo", path: "/Users/testuser/repofoo"), // prefix match (800)
            makeEntry(name: "myrepo", path: "/Users/testuser/myrepo") // contains match (300)
        ]
        // Give "myrepo" enough usage to overtake (need > 500 points; 300 + 50*4 = 500 — same)
        // Actually 300 + 50*4 = 500, still less than 800. Let's test a close case.
        // "repofoo": 800 + 0 = 800; "myrepo": 300 + 50*4 = 500
        let usage = ["myrepo": 50] // key is entry.id = url.path
        let usageByID = [entries[1].id: 50]
        let result = FolderMatcher.rank(query: "repo", entries: entries, usage: usageByID, home: home)
        // repofoo still wins (800 > 500)
        #expect(result.first?.name == "repofoo")
    }

    @Test func usageBonusPromotesWhenScoresAreClose() {
        // Two "contains" matches; usage tips the balance
        let entries = [
            makeEntry(name: "myrepo", path: "/Users/testuser/myrepo"),
            makeEntry(name: "xrepo", path: "/Users/testuser/xrepo")
        ]
        // Both are "contains" matches for "repo" → both score 300
        // Add usage to "myrepo"
        let usageByID = [entries[0].id: 10]
        let result = FolderMatcher.rank(query: "repo", entries: entries, usage: usageByID, home: home)
        #expect(result.first?.name == "myrepo")
    }

    // MARK: Limit

    @Test func limitCapsResults() {
        let entries = (0 ..< 20).map { i in
            makeEntry(name: "folder\(i)", path: "/Users/testuser/folder\(i)")
        }
        let result = FolderMatcher.rank(query: "folder", entries: entries, usage: [:], home: home, limit: 5)
        #expect(result.count <= 5)
    }

    // MARK: Ties — shorter path first, then alphabetical

    @Test func tiesBreakByShorterPathFirst() {
        let entries = [
            makeEntry(name: "repo", path: "/Users/testuser/a/b/c/repo"),
            makeEntry(name: "repo", path: "/Users/testuser/repo")
        ]
        let result = FolderMatcher.rank(query: "repo", entries: entries, usage: [:], home: home)
        #expect(result.first?.url.path == "/Users/testuser/repo")
    }

    @Test func tiesBreakAlphabeticallyWhenSameLength() {
        let entries = [
            makeEntry(name: "repo", path: "/Users/testuser/z/repo"),
            makeEntry(name: "repo", path: "/Users/testuser/a/repo")
        ]
        let result = FolderMatcher.rank(query: "repo", entries: entries, usage: [:], home: home)
        #expect(result.first?.url.path == "/Users/testuser/a/repo")
    }
}
