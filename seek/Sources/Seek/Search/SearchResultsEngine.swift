import AppKit
import Foundation

/// The one folder-mode parse: leading whitespace does not change the meaning of a query,
/// so `"  /repo"` is folder mode with needle `"repo"`, and `"/ "` is a bare `"/"` (recents),
/// not a blank list.
enum FolderQueryParsing {
    static func isFolderMode(_ query: String) -> Bool {
        trimmed(query).hasPrefix("/")
    }

    /// Query with the leading folder-mode `"/"` (and surrounding whitespace) removed.
    static func needle(_ query: String) -> String {
        let text = trimmed(query)
        return text.hasPrefix("/") ? String(text.dropFirst()) : text
    }

    private static func trimmed(_ query: String) -> String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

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

    /// Finished app-mode list plus the running entries (the view model derives both the
    /// published running IDs and the path-based green-dot lookup from them).
    var onApps: (@MainActor ([AppEntry], [AppEntry]) -> Void)?
    var onFolders: (@MainActor ([FolderEntry]) -> Void)?

    private var currentQuery = ""
    private var appRankTask: Task<Void, Never>?
    private var appRankGeneration = 0
    private var folderRankTask: Task<Void, Never>?
    private var folderRankGeneration = 0

    /// Running apps, fetched lazily and cached until the workspace reports a
    /// launch/termination (or the panel resets): querying `NSWorkspace` on every
    /// keystroke is wasteful.
    private var cachedRunning: [AppEntry]?
    private nonisolated(unsafe) var workspaceObservers: [NSObjectProtocol] = []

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
        // NOTE: `coordinator.onChange` is wired once, by the view model (it forwards scan
        // state to the UI and re-ranks through `folderScanDidChange`) — do not wire it here.
        catalog.onUpdate = { [weak self] in self?.appIndexDidUpdate() }
        workspaceObservers = [
            NSWorkspace.didLaunchApplicationNotification,
            NSWorkspace.didTerminateApplicationNotification
        ].map { name in
            NotificationCenter.default.addObserver(forName: name, object: NSWorkspace.shared, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.runningAppsChanged() }
            }
        }
    }

    deinit {
        for observer in workspaceObservers {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    /// Drops the running-apps cache (panel reset); the next query refetches.
    func invalidateRunningCache() {
        cachedRunning = nil
    }

    private func runningAppsChanged() {
        cachedRunning = nil
        guard !FolderQueryParsing.isFolderMode(currentQuery) else { return }
        if isBrowsing(currentQuery) {
            publishBrowsing()
        } else {
            rankApps(currentQuery)
        }
    }

    private func runningEntries() -> [AppEntry] {
        if let cachedRunning { return cachedRunning }
        let running = runningProvider()
        cachedRunning = running
        return running
    }

    /// A keystroke (or a reset) landed. Folder mode never stacks a second scan on a running
    /// one; app mode never leaves stale folder rows behind.
    func queryChanged(_ query: String, isFolderMode: @escaping @MainActor () -> Bool) {
        currentQuery = query
        // A keystroke supersedes whatever the previous query was still computing; a stale
        // app ranking must not clear the folder rows (and vice versa).
        appRankTask?.cancel()
        folderRankTask?.cancel()
        if FolderQueryParsing.isFolderMode(query) {
            startFolderScanIfNeeded(isFolderMode: isFolderMode)
            updateFolderResults(query)
        } else if isBrowsing(query) {
            publishBrowsing()
        } else {
            rankApps(query)
        }
    }

    private func appIndexDidUpdate() {
        guard !FolderQueryParsing.isFolderMode(currentQuery) else { return }
        if isBrowsing(currentQuery) {
            publishBrowsing()
        } else {
            rankApps(currentQuery)
        }
    }

    func folderScanDidChange(_ event: FolderScanCoordinator.Event) {
        guard event == .results, FolderQueryParsing.isFolderMode(currentQuery) else { return }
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
        let running = runningEntries()
        onFolders?([])
        onApps?(
            Array(BrowsingResults.make(
                entries: catalog.entries, recentPaths: recentApps.paths, running: running
            ).prefix(appsLimit)),
            running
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
            lastUsed: usage.lastUsed,
            limit: appsLimit
        )
        let running = runningEntries()
        appRankTask = Task { [weak self] in
            guard let self else { return }
            let ranked = await ranker.rankApps(input)
            guard !Task.isCancelled, appRankGeneration == generation else { return }
            onFolders?([])
            onApps?(ranked, running)
        }
    }

    private func updateFolderResults(_ query: String) {
        let needle = FolderQueryParsing.needle(query)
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
