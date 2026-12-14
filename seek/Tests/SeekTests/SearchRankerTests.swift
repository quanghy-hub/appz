import Foundation
import Testing

/// Ranking moved off the main thread; the extracted ranker must keep the same ordering.
@Suite("SearchRanker")
struct SearchRankerTests {
    @Test func needleResultsMatchFolderMatcher() {
        let entries = [
            FolderEntry(name: "repo", url: URL(fileURLWithPath: "/Users/test/repo")),
            FolderEntry(name: "report", url: URL(fileURLWithPath: "/Users/test/report")),
            FolderEntry(name: "unrelated", url: URL(fileURLWithPath: "/Users/test/unrelated"))
        ]
        let query = SearchRanker.FolderQuery(
            needle: "rep",
            entries: entries,
            usage: [:],
            home: "/Users/test",
            recentPaths: [],
            limit: 8
        )
        let expected = FolderMatcher.rank(
            query: "rep", entries: entries, usage: [:], home: "/Users/test", limit: 8
        )
        #expect(SearchRanker.folderResults(query).map(\.id) == expected.map(\.id))
        #expect(SearchRanker.folderResults(query).first?.name == "repo")
    }

    @Test func emptyNeedlePrefersRecentsThenUsage() {
        let recents = ["/Users/test/recent"]
        let used = FolderEntry(name: "used", url: URL(fileURLWithPath: "/Users/test/used"))
        let entries = [used, FolderEntry(name: "fresh", url: URL(fileURLWithPath: "/Users/test/fresh"))]
        let query = SearchRanker.FolderQuery(
            needle: "",
            entries: entries,
            usage: [used.id: 3],
            home: "/Users/test",
            recentPaths: recents,
            limit: 10
        )
        // Only the recent path exists according to the probe; used folders come next.
        let fileSystem = SearchRanker.FileSystemProbe { path in
            path == "/Users/test/recent" ? true : nil
        }
        let results = SearchRanker.folderResults(query, fileSystem: fileSystem)
        #expect(results.map(\.url.path) == ["/Users/test/recent", "/Users/test/used"])
    }
}
