import Foundation
import Testing

/// `QueryRanker` is the pure ranking seam: same order as the matchers, always computed off the
/// main actor, and never paying an executor hop for a bare "/".
@MainActor
@Suite("QueryRanker")
struct QueryRankerTests {
    /// Records whether each operation ran on the main thread.
    private final class ThreadLog: @unchecked Sendable {
        private let lock = NSLock()
        private var flags: [Bool] = []

        func record(_ isMain: Bool) {
            lock.lock()
            flags.append(isMain)
            lock.unlock()
        }

        var values: [Bool] {
            lock.lock()
            defer { lock.unlock() }
            return flags
        }
    }

    private struct ProbeExecutor: SearchExecutor {
        let record: @Sendable (Bool) -> Void

        func run<T: Sendable>(
            _ operation: @escaping @Sendable () -> T,
            onCancel: @escaping @Sendable () -> Void
        ) async -> T {
            await DispatchSearchExecutor.shared.run({
                record(Thread.isMainThread)
                return operation()
            }, onCancel: onCancel)
        }
    }

    private static let apps = [
        AppEntry(
            name: "Safari", fileName: "Safari",
            url: URL(fileURLWithPath: "/Applications/Safari.app"), bundleID: "com.apple.Safari"
        ),
        AppEntry(
            name: "Xcode", fileName: "Xcode",
            url: URL(fileURLWithPath: "/Applications/Xcode.app"), bundleID: "com.apple.dt.Xcode"
        )
    ]

    private static let folders = [
        FolderEntry(name: "repo", url: URL(fileURLWithPath: "/Users/testuser/repo")),
        FolderEntry(name: "release", url: URL(fileURLWithPath: "/Users/testuser/src/release"))
    ]

    private func ranker(_ log: ThreadLog) -> QueryRanker {
        QueryRanker(executor: ProbeExecutor { log.record($0) })
    }

    private func folderQuery(needle: String, recentPaths: [String] = []) -> SearchRanker.FolderQuery {
        SearchRanker.FolderQuery(
            needle: needle,
            entries: Self.folders,
            usage: [:],
            home: "/Users/testuser",
            recentPaths: recentPaths,
            limit: 100
        )
    }

    @Test func appRankingRunsOffTheMainActor() async {
        let log = ThreadLog()
        let ranked = await ranker(log).rankApps(
            QueryRanker.AppQuery(needle: "saf", entries: Self.apps, usage: [:], limit: 50)
        )
        #expect(log.values == [false], "app ranking must not run on the main actor")
        #expect(ranked.map(\.name) == ["Safari"])
    }

    @Test func folderRankingRunsOffTheMainActorAndMatchesByName() async {
        let log = ThreadLog()
        let ranked = await ranker(log).rankFolders(folderQuery(needle: "rep"))
        #expect(log.values == [false], "folder ranking must not run on the main actor")
        #expect(ranked.map(\.name) == ["repo"])
    }

    @Test func pathNeedleMatchesTheAbbreviatedParentPath() async {
        let log = ThreadLog()
        let ranked = await ranker(log).rankFolders(folderQuery(needle: "src/rel"))
        #expect(ranked.map(\.name) == ["release"])
    }

    @Test func homePrefixIsAbbreviatedInPathMode() async {
        let log = ThreadLog()
        let ranked = await ranker(log).rankFolders(folderQuery(needle: "~/repo"))
        #expect(ranked.map(\.name) == ["repo"])
    }

    @Test func emptyNeedleShowsHistoryWithoutAnExecutorHop() {
        let log = ThreadLog()
        let results = ranker(log).immediateFolders(
            folderQuery(needle: "", recentPaths: [Self.folders[1].url.path])
        )
        #expect(results.map(\.name) == ["release"])
        #expect(log.values.isEmpty, "a bare / must stay synchronous")
    }
}
