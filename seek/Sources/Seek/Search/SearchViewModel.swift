import AppKit
import Combine

/// Presentation layer: published state plus thin intent forwarders. The app index, the folder
/// scan lifecycle and the (off-main) ranking live behind `AppCatalog`,
/// `FolderScanCoordinator`, `SearchResultsEngine` and `QueryRanker`
/// (see `SearchViewModel+Composition.swift` for the wiring).
@MainActor
final class SearchViewModel: ObservableObject {
    static let appResultsLimit = SearchLimits.appResultsLimit
    static let folderResultsLimit = SearchLimits.folderResultsLimit
    static let iconCacheLimit = SearchLimits.iconCacheLimit

    @Published var query: String = "" {
        didSet {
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
    /// Running apps by bundle path: the green-dot lookup key, so a bundleID-less catalog
    /// entry still matches a running entry that carries a bundleID (and vice versa).
    @Published private(set) var runningPaths: Set<String> = []
    @Published var selectedIndex: Int = 0
    /// Index selected by a hover, so the list does not `scrollTo` under the cursor.
    @Published private(set) var hoveredIndex: Int?

    @Published private(set) var folderResults: [FolderEntry] = []
    /// Identity of the row that was copied, independent of the quoting used for the pasteboard.
    @Published private(set) var copiedFolderID: String?
    /// Whether the last copy wrote a shell-quoted path.
    @Published private(set) var copiedQuoted = false
    /// Inline launch failure shown in the panel; the panel stays open until a launch succeeds.
    @Published private(set) var launchError: String?

    var isFolderMode: Bool {
        FolderQueryParsing.isFolderMode(query)
    }

    /// Green-dot test: matches by path first, then by the published id set.
    func isRunning(_ entry: AppEntry) -> Bool {
        runningPaths.contains(entry.url.path) || runningIDs.contains(entry.id)
    }

    /// The single status-row text source (panel height derives from it too).
    var statusText: String? {
        if let launchError {
            return launchError
        }
        if isScanning {
            return visibleCount > 0 ? scanningText : nil
        }
        return scanIssueText
    }

    private var isScanning: Bool {
        isFolderMode ? isFolderScanning : isAppScanning
    }

    private var scanningText: String {
        isFolderMode ? "Đang quét thư mục…" : "Đang tải ứng dụng…"
    }

    /// Scan problems stay visible even when the result list is empty.
    private var scanIssueText: String? {
        var parts: [String] = []
        if let status = folderScanStatus {
            parts.append(status)
        }
        if !folderScanUnreadableRoots.isEmpty {
            let roots = folderScanUnreadableRoots
                .map { AbbreviatedPath.abbreviatedPath($0.path, home: home) }
                .joined(separator: ", ")
            parts.append("Không đọc được: \(roots)")
        }
        if isFolderScanTruncated {
            parts.append(
                "Kết quả quét bị giới hạn (độ sâu tối đa \(FdIndexer.defaultMaxDepth), thư mục bị loại trừ) có thể ẩn kết quả — thu hẹp thư mục gốc để thấy đủ."
            )
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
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

    var selectedFolder: FolderEntry? {
        selection.folder
    }

    /// Called after every launch/reveal so the panel can dismiss itself.
    var onLaunched: (() -> Void)? {
        didSet { actions.onLaunched = onLaunched }
    }

    /// Exposed (internal) so tests can assert on the catalog/coordinator directly
    /// instead of through accessors on this view model.
    let catalog: AppCatalog
    let coordinator: FolderScanCoordinator
    private let home: String
    private let engine: SearchResultsEngine
    private let actions: SearchActions
    private let icons: AppzFileIconCache

    private var selection: SearchSelection {
        SearchSelection(apps: results, folders: folderResults, isFolderMode: isFolderMode, index: selectedIndex)
    }

    private var visibleCount: Int {
        isFolderMode ? folderResults.count : results.count
    }

    init(
        catalog: AppCatalog,
        coordinator: FolderScanCoordinator,
        engine: SearchResultsEngine,
        actions: SearchActions,
        icons: AppzFileIconCache? = nil,
        home: String = NSHomeDirectory()
    ) {
        self.catalog = catalog
        self.coordinator = coordinator
        self.home = home
        self.engine = engine
        self.actions = actions
        // One injected icon cache for the whole panel (app + folder rows).
        self.icons = icons ?? .shared
        // Forward scan-state changes so the scanning row appears immediately; the
        // engine still owns the re-ranking reaction to finished results.
        coordinator.onChange = { [weak self, weak engine] event in
            guard let self else { return }
            if event == .state { objectWillChange.send() }
            engine?.folderScanDidChange(event)
        }
        engine.onApps = { [weak self] apps, running in self?.publish(apps, running: running) }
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
        copiedFolderID = nil
        copiedQuoted = false
        launchError = nil
        hoveredIndex = nil
        engine.invalidateRunningCache()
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
        _ = path
        copiedFolderID = folder.id
        copiedQuoted = quoted
    }

    func icon(for entry: AppEntry) -> NSImage {
        icons.icon(forPath: entry.url.path)
    }

    func icon(forPath path: String) -> NSImage {
        icons.icon(forPath: path)
    }

    /// Results arrive off the main actor, so the selection may now point past the last row.
    private func publish(_ apps: [AppEntry], running: [AppEntry]) {
        results = apps
        runningIDs = Set(running.map(\.id))
        runningPaths = Set(running.map(\.url.path))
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
