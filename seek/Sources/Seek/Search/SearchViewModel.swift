import AppKit
import AppzUI
import Combine

/// Presentation layer: published state plus thin intent forwarders. The app index, the folder
/// scan lifecycle and the (off-main) ranking live behind `AppCatalog`,
/// `FolderScanCoordinator`, `SearchResultsEngine` and `QueryRanker`
/// (see `SearchViewModel+Composition.swift` for the wiring).
@MainActor
final class SearchViewModel: ObservableObject {
    static let appResultsLimit = 50
    static let folderResultsLimit = 100
    static let iconCacheLimit = 200

    @Published var query: String = "" {
        didSet {
            copiedPath = nil
            copiedFolderID = nil
            copiedQuoted = false
            launchError = nil
            hoveredIndex = nil
            engine.queryChanged(query) { [weak self] in self?.isFolderMode ?? false }
            selectedIndex = 0
        }
    }

    @Published private(set) var results: [AppEntry] = []
    @Published private(set) var runningIDs: Set<String> = []
    @Published var selectedIndex: Int = 0
    /// Index selected by a hover, so the list does not `scrollTo` under the cursor.
    @Published private(set) var hoveredIndex: Int?

    @Published private(set) var folderResults: [FolderEntry] = []
    @Published private(set) var copiedPath: String?
    /// Identity of the row that was copied, independent of the quoting used for the pasteboard.
    @Published private(set) var copiedFolderID: String?
    /// Whether the last copy wrote a shell-quoted path.
    @Published private(set) var copiedQuoted = false
    /// Inline launch failure shown in the panel; the panel stays open until a launch succeeds.
    @Published private(set) var launchError: String?

    var isFolderMode: Bool {
        query.hasPrefix("/")
    }

    /// True while an fd/DFS scan is in flight; a second scan is not started from keystrokes.
    var isFolderScanning: Bool {
        coordinator.isScanning
    }

    /// True while the first app scan is in flight.
    var isAppScanning: Bool {
        catalog.isScanning
    }

    /// Non-fatal scan problem (timeout/cancel/crash) the status row shows to the user.
    var folderScanStatus: String? {
        coordinator.status
    }

    var folderScanUnreadableRoots: [URL] {
        coordinator.unreadableRoots
    }

    var isFolderScanTruncated: Bool {
        coordinator.truncated
    }

    /// Cache of the last app scan (empty until the first scan lands).
    var entries: [AppEntry] {
        catalog.entries
    }

    var lastFolderScanDateForTest: Date? {
        coordinator.lastScanDate
    }

    var selectedFolder: FolderEntry? {
        selection.folder
    }

    /// Called after every launch/reveal so the panel can dismiss itself.
    var onLaunched: (() -> Void)? {
        didSet { actions.onLaunched = onLaunched }
    }

    private let catalog: AppCatalog
    private let coordinator: FolderScanCoordinator
    private let engine: SearchResultsEngine
    private let actions: SearchActions
    private let icons = AppzFileIconCache(limit: SearchViewModel.iconCacheLimit)

    private var selection: SearchSelection {
        SearchSelection(apps: results, folders: folderResults, isFolderMode: isFolderMode, index: selectedIndex)
    }

    private var visibleCount: Int {
        isFolderMode ? folderResults.count : results.count
    }

    init(catalog: AppCatalog, coordinator: FolderScanCoordinator, engine: SearchResultsEngine, actions: SearchActions) {
        self.catalog = catalog
        self.coordinator = coordinator
        self.engine = engine
        self.actions = actions
        engine.onApps = { [weak self] apps, runningIDs in self?.publish(apps, runningIDs: runningIDs) }
        engine.onFolders = { [weak self] folders in self?.publish(folders) }
        actions.onError = { [weak self] message in self?.launchError = message }
    }

    @discardableResult
    func refreshIndex(force: Bool = false) -> Bool {
        catalog.refresh(force: force)
    }

    /// Drops the app-scan cooldown so apps installed while the panel was hidden show up on the
    /// next opening instead of up to `minRefreshInterval` later.
    func invalidateAppRefreshCooldown() {
        catalog.invalidateCooldown()
    }

    @discardableResult
    func refreshFolderIndex(force: Bool = false) -> Bool {
        coordinator.refresh(force: force)
    }

    func foldersRootsChanged() {
        coordinator.rootsChanged()
    }

    /// Cancels every in-flight scan and ranking (panel dismissed, app terminating).
    func cancelScans() {
        catalog.cancel()
        coordinator.cancel()
        engine.cancel()
    }

    func hoverSelect(_ index: Int) {
        guard (0 ..< visibleCount).contains(index) else { return }
        hoveredIndex = index
        selectedIndex = index
    }

    func moveSelection(by delta: Int) {
        hoveredIndex = nil
        guard visibleCount > 0 else { return }
        selectedIndex = min(max(selectedIndex + delta, 0), visibleCount - 1)
    }

    func reset() {
        copiedPath = nil
        copiedFolderID = nil
        copiedQuoted = false
        launchError = nil
        hoveredIndex = nil
        query = "" // didSet runs the engine, which rebuilds the browsing list
    }

    func launchSelected() {
        if isFolderMode {
            openSelectedFolder()
        } else {
            actions.confirm(selection)
        }
    }

    func launch(_ entry: AppEntry) {
        actions.launch(entry)
    }

    func revealSelected() {
        if isFolderMode {
            revealSelectedFolder()
        } else {
            actions.reveal(selection)
        }
    }

    func openSelectedFolder() {
        actions.open(selectedFolder)
    }

    func revealSelectedFolder() {
        actions.reveal(selectedFolder)
    }

    func copySelectedPath(quoted: Bool) {
        guard let folder = selectedFolder,
              let path = actions.copyPath(folder, quoted: quoted)
        else { return }
        copiedPath = path
        copiedFolderID = folder.id
        copiedQuoted = quoted
    }

    func icon(for entry: AppEntry) -> NSImage {
        icons.icon(forPath: entry.url.path)
    }

    /// Results arrive off the main actor, so the selection may now point past the last row.
    private func publish(_ apps: [AppEntry], runningIDs: Set<String>) {
        results = apps
        self.runningIDs = runningIDs
        clampSelection()
    }

    private func publish(_ folders: [FolderEntry]) {
        folderResults = folders
        clampSelection()
    }

    private func clampSelection() {
        selectedIndex = min(selectedIndex, max(visibleCount - 1, 0))
    }
}
