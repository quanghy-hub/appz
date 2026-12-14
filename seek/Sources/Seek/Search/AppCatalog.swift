import Foundation

/// Owns the app index: the (blocking) scan, its cached result and the refresh cooldown.
/// The scan lifecycle itself lives in the shared `ScanController`.
@MainActor
final class AppCatalog {
    private let usage: UsageStore
    private let scanRoots: [URL]
    private let controller: ScanController<[AppEntry]>

    private(set) var entries: [AppEntry] = []

    var lastScanDate: Date? {
        controller.lastScanDate
    }

    /// True while the app scan is in flight so the panel can show progress instead of an empty list.
    var isScanning: Bool {
        controller.isScanning
    }

    /// Called on the main actor after a scan superseded nothing and `entries` changed.
    var onUpdate: (@MainActor () -> Void)?

    init(
        scanner: @escaping @Sendable () async -> [AppEntry],
        usage: UsageStore,
        now: @escaping () -> Date = { Date() },
        minRefreshInterval: TimeInterval = SearchTuning.minRefreshInterval,
        scanRoots: [URL] = AppScanner.defaultRoots
    ) {
        self.usage = usage
        self.scanRoots = scanRoots
        controller = ScanController<[AppEntry]>(
            scanner: { _ in await scanner() },
            rootsProvider: { scanRoots },
            now: now,
            minRefreshInterval: minRefreshInterval,
            supersedesWhenScanning: true
        )
        controller.onResult = { [weak self] found, _ in self?.apply(found) }
        // An empty result over a previously non-empty index is treated as a failed scan:
        // no cooldown stamp, so the next panel opening retries immediately.
        controller.isFailureResult = { [weak self] found in
            found.isEmpty && !(self?.entries.isEmpty ?? true)
        }
    }

    /// Starts a scan unless one already ran within `minRefreshInterval` (and `force` is false).
    /// A new scan supersedes the previous one: the older task is cancelled and its result is
    /// rejected by generation.
    @discardableResult
    func refresh(force: Bool = false) -> Bool {
        controller.refresh(force: force)
    }

    /// Drops the cooldown so apps installed while the panel was hidden show up on the next
    /// opening instead of up to `minRefreshInterval` later.
    func invalidateCooldown() {
        controller.invalidateCooldown()
    }

    /// Cancels the in-flight scan; its result is discarded.
    func cancel() {
        controller.cancel()
    }

    private func apply(_ found: [AppEntry]) {
        // Keep the previous (good) index when a scan comes back empty over it.
        if found.isEmpty, !entries.isEmpty {
            onUpdate?()
            return
        }
        entries = found
        if !found.isEmpty {
            // Entries under a currently unmounted root are kept for a grace period.
            // Keep usage keyed by either id or path (bundleID-less entries).
            usage.prune(keeping: Set(found.flatMap { [$0.id, $0.url.path] }), roots: scanRoots)
        }
        onUpdate?()
    }
}

/// App scan entry point: the directory walk runs on the injected executor, never on the main
/// actor, using structured concurrency only.
enum AppScanService {
    static func scan(
        roots: [URL] = AppScanner.defaultRoots,
        executor: SearchExecutor = DispatchSearchExecutor.shared
    ) async -> [AppEntry] {
        await executor.runCancellable { AppScanner.scan(roots: roots) } ?? []
    }
}
