import Foundation

/// Pure ranking for both result modes. Every pass over the catalog runs on the injected
/// executor, so the main actor only publishes finished, still-relevant results.
struct QueryRanker: Sendable {
    /// Immutable inputs of one app-mode ranking (app mode has no folder matcher).
    struct AppQuery: Sendable {
        var needle: String
        var entries: [AppEntry]
        var usage: [String: Int]
        var limit: Int
    }

    private let executor: SearchExecutor

    init(executor: SearchExecutor = DispatchSearchExecutor.shared) {
        self.executor = executor
    }

    func rankApps(_ query: AppQuery) async -> [AppEntry] {
        await executor.run {
            AppMatcher.rank(
                query: query.needle,
                entries: query.entries,
                usage: query.usage,
                limit: query.limit
            )
        }
    }

    func rankFolders(_ query: SearchRanker.FolderQuery) async -> [FolderEntry] {
        await executor.run { SearchRanker.folderResults(query) }
    }

    /// Bare "/": recent history must be visible immediately, and the two passes over the
    /// (already cached) scan result are cheap compared to a full needle ranking — they stay
    /// on the caller's actor instead of paying an executor hop.
    func immediateFolders(_ query: SearchRanker.FolderQuery) -> [FolderEntry] {
        SearchRanker.folderResults(query)
    }
}
