import Foundation

/// Pure ranking for both result modes. Every pass over the catalog runs on the injected
/// executor, so the main actor only publishes finished, still-relevant results.
///
/// The executor is injected (no default): the concrete `DispatchSearchExecutor` lives in the
/// app target, which wires it at the composition root.
public struct QueryRanker: Sendable {
    /// Immutable inputs of one app-mode ranking (app mode has no folder matcher).
    public struct AppQuery: Sendable {
        public var needle: String
        public var entries: [AppEntry]
        public var usage: [String: Int]
        /// Last-launch stamps keyed like `usage`; breaks equal-score ties (most recent first).
        public var lastUsed: [String: Date]
        public var limit: Int

        public init(needle: String, entries: [AppEntry], usage: [String: Int], lastUsed: [String: Date] = [:], limit: Int) {
            self.needle = needle
            self.entries = entries
            self.usage = usage
            self.lastUsed = lastUsed
            self.limit = limit
        }
    }

    private let executor: any SearchExecutor

    public init(executor: any SearchExecutor) {
        self.executor = executor
    }

    public func rankApps(_ query: AppQuery) async -> [AppEntry] {
        await executor.runCancellable {
            AppMatcher.rank(
                query: query.needle,
                entries: query.entries,
                usage: query.usage,
                lastUsed: query.lastUsed,
                limit: query.limit
            )
        } ?? []
    }

    public func rankFolders(_ query: SearchRanker.FolderQuery) async -> [FolderEntry] {
        await executor.runCancellable { SearchRanker.folderResults(query) } ?? []
    }

    /// Bare "/": recent history must be visible immediately, and the two passes over the
    /// (already cached) scan result are cheap compared to a full needle ranking — they stay
    /// on the caller's actor instead of paying an executor hop.
    public func immediateFolders(_ query: SearchRanker.FolderQuery) -> [FolderEntry] {
        SearchRanker.folderResults(query)
    }
}
