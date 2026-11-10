import AppKit
import AppzFoundation
import Combine

private let searchLogger = AppLogger.make(category: "Search")

// MARK: - SearchViewModel

@MainActor
final class SearchViewModel: ObservableObject {
    static let appResultsLimit = 50
    static let folderResultsLimit = 100

    @Published var query: String = "" {
        didSet {
            copiedPath = nil
            updateResults()
        }
    }

    @Published private(set) var results: [AppEntry] = []
    @Published private(set) var runningIDs: Set<String> = []
    @Published var selectedIndex: Int = 0

    // MARK: Folder mode

    var isFolderMode: Bool {
        query.hasPrefix("/")
    }

    @Published private(set) var folderResults: [FolderEntry] = []
    @Published private(set) var copiedPath: String?

    var selectedFolder: FolderEntry? {
        guard isFolderMode, folderResults.indices.contains(selectedIndex) else { return nil }
        return folderResults[selectedIndex]
    }

    var onLaunched: (() -> Void)?

    // MARK: Dependencies

    private let scanner: @Sendable () async -> [AppEntry]
    let launcher: @MainActor (AppEntry, @escaping (Error?) -> Void) -> Void
    private let now: () -> Date
    private let folderScanner: @Sendable ([URL]) async -> FolderScanResult
    private let folderRootsProvider: () -> [URL]
    private let folderOpener: @MainActor (URL) -> Void
    private let folderRevealer: @MainActor (URL) -> Void
    private let pathPasteboardWriter: @MainActor (String) -> Void

    // MARK: State

    private(set) var entries: [AppEntry] = []
    let usage: UsageStore
    let folderUsage: UsageStore
    let recentApps: RecentStore
    let recentFolders: RecentStore
    private let runningProvider: @MainActor () -> [AppEntry]
    private let iconCache = NSCache<NSString, NSImage>()
    let home: String
    let minRefreshInterval: TimeInterval

    private var lastScanDate: Date?
    private var refreshTask: Task<Void, Never>?
    private var scanGeneration: Int = 0

    private(set) var lastFolderScanDate: Date?
    private var folderRefreshTask: Task<Void, Never>?
    private var folderScanGeneration: Int = 0
    private var folderEntries: [FolderEntry] = []

    var lastFolderScanDateForTest: Date? {
        lastFolderScanDate
    }

    private var isBrowsing: Bool {
        query.trimmingCharacters(in: .whitespaces).isEmpty
    }

    // MARK: Init

    init(
        usage: UsageStore,
        runningProvider: @escaping @MainActor () -> [AppEntry] = { RunningApps.current(limit: 30) },
        scanner: @escaping @Sendable () async -> [AppEntry] = {
            await Task.detached(priority: .userInitiated) { AppScanner.scan() }.value
        },
        launcher: @escaping @MainActor (AppEntry, @escaping (Error?) -> Void) -> Void = { entry, completion in
            NSWorkspace.shared.openApplication(
                at: entry.url, configuration: NSWorkspace.OpenConfiguration()
            ) { _, error in completion(error) }
        },
        minRefreshInterval: TimeInterval = 10,
        now: @escaping () -> Date = { Date() },
        folderScanner: @escaping @Sendable ([URL]) async -> FolderScanResult = { roots in
            await Task.detached(priority: .userInitiated) {
                FdIndexer.scan(roots: roots) ?? FolderIndexer.scan(roots: roots)
            }.value
        },
        folderRootsProvider: @escaping () -> [URL] = {
            SeekSettings.defaultFolderRoots(home: NSHomeDirectory())
                .map { URL(fileURLWithPath: $0, isDirectory: true) }
        },
        folderOpener: @escaping @MainActor (URL) -> Void = { NSWorkspace.shared.open($0) },
        folderRevealer: @escaping @MainActor (URL) -> Void = {
            NSWorkspace.shared.activateFileViewerSelecting([$0])
        },
        pathPasteboardWriter: @escaping @MainActor (String) -> Void = { path in
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(path, forType: .string)
        },
        home: String = NSHomeDirectory(),
        folderUsage: UsageStore? = nil,
        recentApps: RecentStore? = nil,
        recentFolders: RecentStore? = nil
    ) {
        self.usage = usage
        self.folderUsage = folderUsage ?? UsageStore(defaults: usage.defaults, key: "seek.folderUsage")
        self.recentApps = recentApps ?? RecentStore(defaults: usage.defaults, key: "seek.recentApps")
        self.recentFolders = recentFolders ?? RecentStore(defaults: usage.defaults, key: "seek.recentFolders")
        self.runningProvider = runningProvider
        self.scanner = scanner
        self.launcher = launcher
        self.minRefreshInterval = minRefreshInterval
        self.now = now
        self.folderScanner = folderScanner
        self.folderRootsProvider = folderRootsProvider
        self.folderOpener = folderOpener
        self.folderRevealer = folderRevealer
        self.pathPasteboardWriter = pathPasteboardWriter
        self.home = home
    }
}

// MARK: - App index refresh

extension SearchViewModel {
    @discardableResult
    func refreshIndex(force: Bool = false) -> Bool {
        if !force, let last = lastScanDate, now().timeIntervalSince(last) < minRefreshInterval {
            return false
        }
        refreshTask?.cancel()
        scanGeneration &+= 1
        let generation = scanGeneration
        refreshTask = Task { [weak self] in
            guard let self else { return }
            let found = await scanner()
            guard !Task.isCancelled, scanGeneration == generation else { return }
            entries = found
            lastScanDate = now()
            if !found.isEmpty {
                usage.prune(keeping: Set(found.map(\.id)))
            }
            runningIDs = Set(runningProvider().map(\.id))
            if isBrowsing {
                if !isFolderMode {
                    results = computeBrowsingResults()
                    selectedIndex = min(selectedIndex, max(results.count - 1, 0))
                }
                return
            }
            if !isFolderMode {
                results = AppMatcher.rank(
                    query: query,
                    entries: entries,
                    usage: usage.counts,
                    limit: Self.appResultsLimit
                )
                selectedIndex = min(selectedIndex, max(results.count - 1, 0))
            }
        }
        return true
    }
}

// MARK: - Folder index refresh

extension SearchViewModel {
    @discardableResult
    func refreshFolderIndex(force: Bool = false) -> Bool {
        if !force, let last = lastFolderScanDate, now().timeIntervalSince(last) < minRefreshInterval {
            return false
        }
        folderRefreshTask?.cancel()
        folderScanGeneration &+= 1
        let generation = folderScanGeneration
        let roots = folderRootsProvider()
        folderRefreshTask = Task { [weak self] in
            guard let self else { return }
            let result = await folderScanner(roots)
            guard !Task.isCancelled, folderScanGeneration == generation else { return }
            folderEntries = result.entries
            lastFolderScanDate = now()
            if !result.entries.isEmpty, !result.truncated {
                folderUsage.prune(keeping: Set(result.entries.map(\.id)))
            }
            if isFolderMode {
                updateFolderResults()
            }
        }
        return true
    }

    func foldersRootsChanged() {
        lastFolderScanDate = nil
        refreshFolderIndex(force: true)
    }
}

// MARK: - Navigation & results

extension SearchViewModel {
    private func updateResults() {
        if isFolderMode {
            if folderEntries.isEmpty, lastFolderScanDate == nil {
                refreshFolderIndex(force: true)
            } else {
                refreshFolderIndex(force: false)
            }
            updateFolderResults()
        } else if isBrowsing {
            results = computeBrowsingResults()
            folderResults = []
        } else {
            results = AppMatcher.rank(
                query: query,
                entries: entries,
                usage: usage.counts,
                limit: Self.appResultsLimit
            )
            folderResults = []
        }
        selectedIndex = 0
    }

    private func computeBrowsingResults() -> [AppEntry] {
        let running = runningProvider()
        runningIDs = Set(running.map(\.id))
        var seenIDs = Set<String>()
        var list: [AppEntry] = []

        let entriesByPath = Dictionary(entries.map { ($0.url.path, $0) }, uniquingKeysWith: { first, _ in first })

        for path in recentApps.paths {
            if let entry = entriesByPath[path] {
                if seenIDs.insert(entry.id).inserted {
                    list.append(entry)
                }
            } else if FileManager.default.fileExists(atPath: path) {
                let entry = makeAppEntry(from: path)
                if seenIDs.insert(entry.id).inserted {
                    list.append(entry)
                }
            }
        }

        for app in running where seenIDs.insert(app.id).inserted {
            list.append(app)
        }

        return list
    }

    private func makeAppEntry(from path: String) -> AppEntry {
        let url = URL(fileURLWithPath: path)
        let display = FileManager.default.displayName(atPath: path)
        let name = display.hasSuffix(".app") ? String(display.dropLast(4)) : display
        let fileName = url.deletingPathExtension().lastPathComponent
        let bundleID = Bundle(url: url)?.bundleIdentifier
        return AppEntry(
            name: name.isEmpty ? fileName : name,
            fileName: fileName,
            url: url,
            bundleID: bundleID
        )
    }

    func updateFolderResults() {
        let needle = String(query.dropFirst())
        guard !needle.isEmpty else {
            folderResults = computeEmptyFolderResults()
            return
        }
        folderResults = FolderMatcher.rank(
            query: needle,
            entries: folderEntries,
            usage: folderUsage.counts,
            home: home,
            limit: Self.folderResultsLimit
        )
    }

    private func computeEmptyFolderResults() -> [FolderEntry] {
        var seenPaths = Set<String>()
        var list: [FolderEntry] = []

        let entriesByPath = Dictionary(folderEntries.map { ($0.url.path, $0) }, uniquingKeysWith: { first, _ in first })

        for path in recentFolders.paths {
            if let entry = entriesByPath[path] {
                if seenPaths.insert(entry.id).inserted {
                    list.append(entry)
                    if list.count == Self.folderResultsLimit {
                        return list
                    }
                }
            } else {
                var isDir: ObjCBool = false
                if FileManager.default.fileExists(atPath: path, isDirectory: &isDir) {
                    let url = URL(fileURLWithPath: path, isDirectory: isDir.boolValue)
                    let name = url.lastPathComponent.isEmpty ? path : url.lastPathComponent
                    let entry = FolderEntry(name: name, url: url, isDirectory: isDir.boolValue)
                    if seenPaths.insert(entry.id).inserted {
                        list.append(entry)
                        if list.count == Self.folderResultsLimit {
                            return list
                        }
                    }
                }
            }
        }

        let usedFolders = folderEntries
            .filter { (folderUsage.counts[$0.id] ?? 0) > 0 }
            .sorted {
                let lc = folderUsage.counts[$0.id] ?? 0
                let rc = folderUsage.counts[$1.id] ?? 0
                if lc != rc {
                    return lc > rc
                }
                return $0.url.path.localizedCaseInsensitiveCompare($1.url.path) == .orderedAscending
            }

        for folder in usedFolders where seenPaths.insert(folder.id).inserted {
            list.append(folder)
            if list.count == Self.folderResultsLimit {
                return list
            }
        }

        return list
    }

    func moveSelection(by delta: Int) {
        if isFolderMode {
            guard !folderResults.isEmpty else { return }
            selectedIndex = min(max(selectedIndex + delta, 0), folderResults.count - 1)
        } else {
            guard !results.isEmpty else { return }
            selectedIndex = min(max(selectedIndex + delta, 0), results.count - 1)
        }
    }

    func reset() {
        copiedPath = nil
        query = "" // didSet runs updateResults(), which refreshes runningIDs
    }
}

// MARK: - Launch (apps)

extension SearchViewModel {
    func launchSelected() {
        if isFolderMode {
            openSelectedFolder(); return
        }
        guard results.indices.contains(selectedIndex) else { return }
        launch(results[selectedIndex])
    }

    func launch(_ entry: AppEntry) {
        launcher(entry) { [weak self] error in
            if let error {
                searchLogger.error(
                    "Launch failed for \(entry.fileName, privacy: .public): \(error.localizedDescription, privacy: .public)"
                )
            }
        }
        recentApps.record(entry.url.path)
        usage.recordLaunch(entry)
        onLaunched?()
    }

    func revealSelected() {
        if isFolderMode {
            revealSelectedFolder(); return
        }
        guard results.indices.contains(selectedIndex) else { return }
        NSWorkspace.shared.activateFileViewerSelecting([results[selectedIndex].url])
        onLaunched?()
    }
}

// MARK: - Launch (folders)

extension SearchViewModel {
    func openSelectedFolder() {
        guard let folder = selectedFolder else { return }
        folderOpener(folder.url)
        recordFolderUsage(folder)
        onLaunched?()
    }

    func revealSelectedFolder() {
        guard let folder = selectedFolder else { return }
        folderRevealer(folder.url)
        recordFolderUsage(folder)
        onLaunched?()
    }

    func copySelectedPath(quoted: Bool) {
        guard let folder = selectedFolder else { return }
        let path = quoted ? PathFormatter.shellQuoted(folder.url.path) : folder.url.path
        pathPasteboardWriter(path)
        copiedPath = path
        recordFolderUsage(folder)
    }

    private func recordFolderUsage(_ folder: FolderEntry) {
        recentFolders.record(folder.url.path)
        folderUsage.recordLaunch(AppEntry(
            name: folder.name, fileName: folder.name, url: folder.url, bundleID: nil
        ))
    }
}

// MARK: - Icons

extension SearchViewModel {
    func icon(for entry: AppEntry) -> NSImage {
        let key = NSString(string: entry.url.path)
        if let cached = iconCache.object(forKey: key) {
            return cached
        }
        let image = NSWorkspace.shared.icon(forFile: entry.url.path)
        image.size = NSSize(width: 28, height: 28)
        iconCache.setObject(image, forKey: key)
        return image
    }
}
