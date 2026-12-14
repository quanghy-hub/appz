import Foundation

/// Composition root for `SearchViewModel`: builds the collaborators from the (defaulted)
/// injected seams. Kept separate so the class itself stays presentation-only.
extension SearchViewModel {
    convenience init(
        usage: UsageStore,
        runningProvider: @escaping @MainActor () -> [AppEntry] = SearchDefaults.runningProvider,
        scanner: @escaping @Sendable () async -> [AppEntry] = SearchDefaults.appScanner,
        launcher: @escaping @MainActor (AppEntry, @escaping (Error?) -> Void) -> Void = SearchDefaults.launcher,
        minRefreshInterval: TimeInterval = SearchTuning.minRefreshInterval,
        now: @escaping () -> Date = { Date() },
        folderScanner: @escaping @Sendable ([URL]) async -> FolderScanResult = SearchDefaults.folderScanner,
        folderRootsProvider: @escaping @MainActor () -> [URL] = SearchDefaults.folderRoots,
        folderOpener: @escaping @MainActor (URL) -> Void = SearchDefaults.folderOpener,
        folderRevealer: @escaping @MainActor (URL) -> Void = SearchDefaults.folderRevealer,
        /// Checked open/reveal (reports success); when nil, the Void openers above are
        /// wrapped as always-succeeding (the seam existing callers/tests inject).
        folderOpenerChecked: (@MainActor (URL) -> Bool)? = nil,
        folderRevealerChecked: (@MainActor (URL) -> Bool)? = nil,
        pathPasteboardWriter: @escaping @MainActor (String) -> Void = SearchDefaults.pathPasteboardWriter,
        home: String = NSHomeDirectory(),
        folderUsage: UsageStore? = nil,
        recentApps: RecentStore? = nil,
        recentFolders: RecentStore? = nil,
        folderScanDebounce: Duration = SearchTuning.folderScanDebounce,
        icons: AppzFileIconCache? = nil,
        executor: SearchExecutor = DispatchSearchExecutor.shared
    ) {
        let folderUsage = folderUsage ?? UsageStore(defaults: usage.defaults, key: "seek.folderUsage")
        let recentApps = recentApps ?? RecentStore(defaults: usage.defaults, key: "seek.recentApps")
        let recentFolders = recentFolders ?? RecentStore(defaults: usage.defaults, key: "seek.recentFolders")
        let catalog = AppCatalog(
            scanner: scanner, usage: usage, now: now, minRefreshInterval: minRefreshInterval
        )
        let coordinator = FolderScanCoordinator(
            scanner: folderScanner,
            rootsProvider: folderRootsProvider,
            usage: folderUsage,
            now: now,
            minRefreshInterval: minRefreshInterval,
            debounce: folderScanDebounce
        )
        let engine = SearchResultsEngine(
            catalog: catalog,
            coordinator: coordinator,
            ranker: QueryRanker(executor: executor),
            usage: usage,
            folderUsage: folderUsage,
            recentApps: recentApps,
            recentFolders: recentFolders,
            runningProvider: runningProvider,
            home: home,
            appsLimit: Self.appResultsLimit,
            foldersLimit: Self.folderResultsLimit
        )
        let actions = SearchActions(
            launcher: launcher,
            folderOpener: folderOpenerChecked ?? { url in folderOpener(url); return true },
            folderRevealer: folderRevealerChecked ?? { url in folderRevealer(url); return true },
            pathPasteboardWriter: pathPasteboardWriter,
            usage: usage,
            folderUsage: folderUsage,
            recentApps: recentApps,
            recentFolders: recentFolders
        )
        self.init(catalog: catalog, coordinator: coordinator, engine: engine, actions: actions, icons: icons, home: home)
    }
}
