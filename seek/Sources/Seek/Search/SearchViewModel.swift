import AppKit
import AppzFoundation
import Combine

private let searchLogger = AppLogger.make(category: "Search")

@MainActor
final class SearchViewModel: ObservableObject {
    @Published var query: String = "" {
        didSet { updateResults() }
    }

    @Published private(set) var results: [AppEntry] = []
    @Published private(set) var runningIDs: Set<String> = []
    @Published var selectedIndex: Int = 0
    var onLaunched: (() -> Void)?

    // MARK: - Dependencies

    /// Injected scanner: returns all installed app entries. Default = real AppScanner.
    private let scanner: @Sendable () async -> [AppEntry]

    /// Injected launcher: opens/activates an app. Default = NSWorkspace.
    let launcher: @MainActor (AppEntry, @escaping (Error?) -> Void) -> Void

    /// Injected clock: returns current time. Default = real clock.
    private let now: () -> Date

    // MARK: - State

    private(set) var entries: [AppEntry] = []
    private let usage: UsageStore
    private let runningProvider: @MainActor () -> [AppEntry]
    private let iconCache = NSCache<NSString, NSImage>()

    /// Minimum interval between automatic (non-forced) rescans.
    let minRefreshInterval: TimeInterval

    private var lastScanDate: Date?
    private var refreshTask: Task<Void, Never>?
    private var scanGeneration: Int = 0

    private var isBrowsing: Bool {
        query.trimmingCharacters(in: .whitespaces).isEmpty
    }

    // MARK: - Init

    init(
        usage: UsageStore,
        runningProvider: @escaping @MainActor () -> [AppEntry] = { RunningApps.current() },
        scanner: @escaping @Sendable () async -> [AppEntry] = {
            await Task.detached(priority: .userInitiated) { AppScanner.scan() }.value
        },
        launcher: @escaping @MainActor (AppEntry, @escaping (Error?) -> Void) -> Void = { entry, completion in
            NSWorkspace.shared.openApplication(at: entry.url, configuration: NSWorkspace.OpenConfiguration()) { _, error in
                completion(error)
            }
        },
        minRefreshInterval: TimeInterval = 10,
        now: @escaping () -> Date = { Date() }
    ) {
        self.usage = usage
        self.runningProvider = runningProvider
        self.scanner = scanner
        self.launcher = launcher
        self.minRefreshInterval = minRefreshInterval
        self.now = now
    }

    // MARK: - Refresh

    /// Rescans the installed-app index.
    /// - Parameter force: If `false` (default), skips the scan when the last completed scan
    ///   is younger than `minRefreshInterval`. The very first call always scans.
    /// - Returns: `true` when a scan was started, `false` when the cooldown skipped it.
    @discardableResult
    func refreshIndex(force: Bool = false) -> Bool {
        if !force, let last = lastScanDate, now().timeIntervalSince(last) < minRefreshInterval {
            return false
        }

        // Cancel any in-flight scan; bump the generation so a stale result cannot land.
        refreshTask?.cancel()
        scanGeneration &+= 1
        let generation = scanGeneration

        refreshTask = Task { [weak self] in
            guard let self else { return }
            let found = await scanner()
            guard !Task.isCancelled, scanGeneration == generation else { return }

            entries = found
            lastScanDate = now()

            // Prune stale usage data only when the scan returned something.
            if !found.isEmpty {
                usage.prune(keeping: Set(found.map(\.id)))
            }

            runningIDs = Set(runningProvider().map(\.id))

            guard !isBrowsing else { return }
            results = AppMatcher.rank(query: query, entries: entries, usage: usage.counts)
            selectedIndex = min(selectedIndex, max(results.count - 1, 0))
        }
        return true
    }

    // MARK: - Navigation

    /// Chưa gõ gì thì hiện app đang chạy; đã gõ thì tìm như cũ.
    private func updateResults() {
        if isBrowsing {
            let running = runningProvider()
            runningIDs = Set(running.map(\.id))
            results = running
        } else {
            results = AppMatcher.rank(query: query, entries: entries, usage: usage.counts)
        }
        selectedIndex = 0
    }

    func moveSelection(by delta: Int) {
        guard !results.isEmpty else { return }
        selectedIndex = min(max(selectedIndex + delta, 0), results.count - 1)
    }

    // MARK: - Launch

    func launchSelected() {
        guard results.indices.contains(selectedIndex) else { return }
        launch(results[selectedIndex])
    }

    func launch(_ entry: AppEntry) {
        launcher(entry) { [weak self] error in
            if let error {
                searchLogger.error("Launch failed for \(entry.fileName, privacy: .public): \(error.localizedDescription, privacy: .public)")
            }
        }
        usage.recordLaunch(entry)
        onLaunched?()
    }

    func revealSelected() {
        guard results.indices.contains(selectedIndex) else { return }
        NSWorkspace.shared.activateFileViewerSelecting([results[selectedIndex].url])
        onLaunched?()
    }

    func reset() {
        runningIDs = Set(runningProvider().map(\.id))
        query = ""
    }

    // MARK: - Icons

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
