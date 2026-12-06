import Foundation
import Testing

/// The usage dictionary must not grow without bound, and must not forget entries that are
/// only temporarily unreachable (unmounted volume).
@MainActor
@Suite("UsageStore caps and grace pruning")
struct UsageStoreCapTests {
    private func entry(_ index: Int) -> AppEntry {
        AppEntry(
            name: "app\(index)",
            fileName: "app\(index)",
            url: URL(fileURLWithPath: "/Applications/app\(index).app"),
            bundleID: nil
        )
    }

    @Test func overflowDropsLeastUsedEntries() throws {
        let suite = "seek.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        var tick = 0.0
        let store = UsageStore(defaults: defaults, key: "seek.folderUsage", now: {
            tick += 1
            return Date(timeIntervalSince1970: tick)
        }, entryLimit: 5)

        // A heavily used entry must survive the cap.
        store.recordLaunch(entry(0))
        store.recordLaunch(entry(0))
        for index in 1 ... 9 {
            store.recordLaunch(entry(index))
        }

        #expect(UsageStore.maxEntries == 5000)
        #expect(store.counts.count == 5)
        #expect(store.counts[entry(0).id] == 2)
        // The newest additions survive, the oldest first-in entries are dropped.
        #expect(store.counts[entry(9).id] != nil)
        #expect(store.counts[entry(1).id] == nil)
    }

    @Test func entriesUnderAMissingRootSurviveTheGracePeriod() throws {
        let suite = "seek.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        var clock = Date(timeIntervalSince1970: 1_000_000)
        let store = UsageStore(defaults: defaults, now: { clock })

        let unmounted = AppEntry(
            name: "Old", fileName: "Old",
            url: URL(fileURLWithPath: "/Volumes/Backup/Projects/old"), bundleID: nil
        )
        let gone = AppEntry(
            name: "Gone", fileName: "Gone",
            url: URL(fileURLWithPath: "/Users/test/Projects/gone"), bundleID: nil
        )
        store.recordLaunch(unmounted)
        store.recordLaunch(gone)

        let roots = [URL(fileURLWithPath: "/Volumes/Backup"), URL(fileURLWithPath: "/Users/test")]
        // /Volumes/Backup is unmounted, /Users/test is mounted.
        let fileExists: (String) -> Bool = { $0 == "/Users/test" }

        // Fresh entry under the missing root: kept.
        store.prune(keeping: [], roots: roots, grace: 3600, fileExists: fileExists)
        #expect(store.counts[unmounted.id] == 1, "an unmounted volume must not lose its usage history")
        #expect(store.counts[gone.id] == nil, "a mounted root means the entry really is gone")

        // Once the entry is older than the grace period it is pruned.
        clock = clock.addingTimeInterval(7200)
        store.prune(keeping: [], roots: roots, grace: 3600, fileExists: fileExists)
        #expect(store.counts[unmounted.id] == nil)
    }

    @Test func pruneWithoutRootsKeepsLegacyBehaviour() throws {
        let suite = "seek.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = UsageStore(defaults: defaults)
        store.recordLaunch(entry(1))
        store.prune(keeping: [entry(1).id])
        #expect(store.counts.count == 1)
        store.prune(keeping: [])
        #expect(store.counts.isEmpty)
    }

    @Test func lastUsedRoundTripsThroughUserDefaults() throws {
        let suite = "seek.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let stamp = Date(timeIntervalSince1970: 2_000_000)
        let store = UsageStore(defaults: defaults, now: { stamp })
        store.recordLaunch(entry(7))

        let reloaded = UsageStore(defaults: defaults)
        #expect(reloaded.lastUsed[entry(7).id]?.timeIntervalSince1970 == stamp.timeIntervalSince1970)
    }
}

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

/// The resign-key debounce must be a pure, testable decision.
@MainActor
@Suite("SearchPanel dismiss policy")
struct SearchPanelDismissPolicyTests {
    @Test func visibleButNoLongerKeyDismisses() {
        #expect(SearchPanel.shouldDismissAfterResign(isVisible: true, isKeyWindow: false))
    }

    @Test func regainedKeyWindowKeepsThePanelOpen() {
        // An IME candidate window steals the key for a moment; focus came back.
        #expect(!SearchPanel.shouldDismissAfterResign(isVisible: true, isKeyWindow: true))
    }

    @Test func hiddenPanelIsNotDismissedTwice() {
        #expect(!SearchPanel.shouldDismissAfterResign(isVisible: false, isKeyWindow: false))
    }
}
