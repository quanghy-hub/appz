import Foundation

/// Turns keystrokes and index/scan updates into the result lists.
///
/// This engine only decides *what* to rank: `QueryRanker` computes the order off the main
/// actor, and the generation counters here drop answers a newer keystroke superseded.
@MainActor
final class SearchResultsEngine {
    private let catalog: AppCatalog
    private let coordinator: FolderScanCoordinator
    private let ranker: QueryRanker
    private let usage: UsageStore
    private let folderUsage: UsageStore
    private let recentApps: RecentStore
    private let recentFolders: RecentStore
    private let runningProvider: @MainActor () -> [AppEntry]
    private let home: String
    private let appsLimit: Int
    private let foldersLimit: Int

    /// Finished app-mode list plus the running app IDs (green dot).
    var onApps: (@MainActor ([AppEntry], Set<String>) -> Void)?
    var onFolders: (@MainActor ([FolderEntry]) -> Void)?

    private var currentQuery = ""
    private var appRankTask: Task<Void, Never>?
    private var appRankGeneration = 0
    private var folderRankTask: Task<Void, Never>?
    private var folderRankGeneration = 0

    init(
        catalog: AppCatalog,
        coordinator: FolderScanCoordinator,
        ranker: QueryRanker,
        usage: UsageStore,
        folderUsage: UsageStore,
        recentApps: RecentStore,
        recentFolders: RecentStore,
        runningProvider: @escaping @MainActor () -> [AppEntry],
        home: String,
        appsLimit: Int,
        foldersLimit: Int
    ) {
        self.catalog = catalog
        self.coordinator = coordinator
        self.ranker = ranker
        self.usage = usage
        self.folderUsage = folderUsage
        self.recentApps = recentApps
        self.recentFolders = recentFolders
        self.runningProvider = runningProvider
        self.home = home
        self.appsLimit = appsLimit
        self.foldersLimit = foldersLimit
        // The engine owns the "index changed" reactions, so the view model holds no bookkeeping of its own.
        catalog.onUpdate = { [weak self] in self?.appIndexDidUpdate() }
        coordinator.onChange = { [weak self] event in self?.folderScanDidChange(event) }
    }

    /// A keystroke (or a reset) landed. Folder mode never stacks a second scan on a running
    /// one; app mode never leaves stale folder rows behind.
    func queryChanged(_ query: String, isFolderMode: @escaping @MainActor () -> Bool) {
        currentQuery = query
        // A keystroke supersedes whatever the previous query was still computing; a stale
        // app ranking must not clear the folder rows (and vice versa).
        appRankTask?.cancel()
        folderRankTask?.cancel()
        if query.hasPrefix("/") {
            startFolderScanIfNeeded(isFolderMode: isFolderMode)
            updateFolderResults(query)
        } else if isBrowsing(query) {
            publishBrowsing()
        } else {
            rankApps(query)
        }
    }

    private func appIndexDidUpdate() {
        guard !currentQuery.hasPrefix("/") else { return }
        if isBrowsing(currentQuery) {
            publishBrowsing()
        } else {
            rankApps(currentQuery)
        }
    }

    private func folderScanDidChange(_ event: FolderScanCoordinator.Event) {
        guard event == .results, currentQuery.hasPrefix("/") else { return }
        updateFolderResults(currentQuery)
    }

    /// Drops every in-flight ranking (panel dismissed, app terminating).
    func cancel() {
        appRankTask?.cancel()
        appRankTask = nil
        folderRankTask?.cancel()
        folderRankTask = nil
    }

    private func isBrowsing(_ query: String) -> Bool {
        query.trimmingCharacters(in: .whitespaces).isEmpty
    }

    private func startFolderScanIfNeeded(isFolderMode: @escaping @MainActor () -> Bool) {
        if coordinator.entries.isEmpty, coordinator.lastScanDate == nil {
            coordinator.scheduleFirstScan(isStillWanted: isFolderMode)
        } else {
            _ = coordinator.refresh(force: false)
        }
    }

    private func publishBrowsing() {
        let running = runningProvider()
        onFolders?([])
        onApps?(
            BrowsingResults.make(
                entries: catalog.entries, recentPaths: recentApps.paths, running: running
            ),
            Set(running.map(\.id))
        )
    }

    private func rankApps(_ query: String) {
        appRankGeneration &+= 1
        let generation = appRankGeneration
        appRankTask?.cancel()
        let input = QueryRanker.AppQuery(
            needle: query,
            entries: catalog.entries,
            usage: usage.counts,
            limit: appsLimit
        )
        let runningIDs = Set(runningProvider().map(\.id))
        appRankTask = Task { [weak self] in
            guard let self else { return }
            let ranked = await ranker.rankApps(input)
            guard !Task.isCancelled, appRankGeneration == generation else { return }
            onFolders?([])
            onApps?(ranked, runningIDs)
        }
    }

    private func updateFolderResults(_ query: String) {
        let needle = String(query.dropFirst())
        folderRankGeneration &+= 1
        let generation = folderRankGeneration
        folderRankTask?.cancel()

        let inputs = SearchRanker.FolderQuery(
            needle: needle,
            entries: coordinator.entries,
            usage: folderUsage.counts,
            home: home,
            recentPaths: recentFolders.paths,
            limit: foldersLimit
        )

        if needle.isEmpty {
            // Bare "/": recent history must be visible immediately, and the two passes over
            // the cached scan result are cheap.
            onFolders?(ranker.immediateFolders(inputs))
            return
        }

        folderRankTask = Task { [weak self] in
            guard let self else { return }
            let ranked = await ranker.rankFolders(inputs)
            guard !Task.isCancelled, folderRankGeneration == generation else { return }
            onFolders?(ranked)
        }
    }
}
