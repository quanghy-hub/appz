import Foundation

/// Owns folder mode's scan lifecycle: typing debounce, single-flight guard, refresh cooldown
/// and the usage prune that follows a complete scan. Scanning itself is delegated to the
/// injected scanner closure; the scan lifecycle lives in the shared `ScanController`.
@MainActor
final class FolderScanCoordinator {
    /// Which published state changed, so the view model only re-ranks when it has to.
    enum Event: Equatable {
        case state
        case results
    }

    private let usage: UsageStore
    private let debouncer: SearchDebouncer
    private let controller: ScanController<FolderScanResult>

    private(set) var entries: [FolderEntry] = []

    var lastScanDate: Date? {
        controller.lastScanDate
    }

    var isScanning: Bool {
        controller.isScanning
    }

    private(set) var status: String?
    private(set) var unreadableRoots: [URL] = []
    private(set) var truncated = false

    var onChange: (@MainActor (Event) -> Void)?

    init(
        scanner: @escaping @Sendable ([URL]) async -> FolderScanResult,
        rootsProvider: @escaping @MainActor () -> [URL],
        usage: UsageStore,
        now: @escaping () -> Date = { Date() },
        minRefreshInterval: TimeInterval = SearchTuning.minRefreshInterval,
        debounce: Duration = SearchTuning.folderScanDebounce
    ) {
        self.usage = usage
        debouncer = SearchDebouncer(delay: debounce)
        controller = ScanController<FolderScanResult>(
            scanner: scanner,
            rootsProvider: rootsProvider,
            now: now,
            minRefreshInterval: minRefreshInterval,
            supersedesWhenScanning: false
        )
        controller.beforeStart = { [weak self] in
            guard let self else { return }
            debouncer.cancel()
            unreadableRoots = []
            truncated = false
        }
        controller.onStateChange = { [weak self] in self?.onChange?(.state) }
        controller.onResult = { [weak self] result, roots in self?.apply(result, roots: roots) }
        // A failed scan that delivered nothing must not start the cooldown: retry right away.
        controller.isFailureResult = { result in result.failure != nil && result.entries.isEmpty }
    }

    /// Starts a scan unless the in-flight guard or the cooldown swallows it.
    /// `force` (roots changed, explicit refresh) supersedes a running scan.
    @discardableResult
    func refresh(force: Bool = false) -> Bool {
        controller.refresh(force: force)
    }

    /// First folder query of a session: wait for a short pause in typing, then scan.
    /// `isStillWanted` lets the caller drop the scan when the query left folder mode.
    func scheduleFirstScan(isStillWanted: @escaping @MainActor () -> Bool) {
        debouncer.schedule { [weak self] in
            guard let self, isStillWanted(), !isScanning, lastScanDate == nil else { return }
            refresh(force: true)
        }
    }

    func rootsChanged() {
        controller.invalidateCooldown()
        refresh(force: true)
    }

    /// Drops the debounce and any in-flight scan (panel dismissed, app terminating).
    func cancel() {
        debouncer.cancel()
        controller.cancel()
    }

    private func apply(_ result: FolderScanResult, roots: [URL]) {
        // A failed/empty scan must not overwrite a good index with nothing.
        if !(result.failure != nil && result.entries.isEmpty) {
            entries = result.entries
        }
        status = result.failure?.userMessage
        unreadableRoots = result.unreadableRoots
        truncated = result.truncated
        if !result.entries.isEmpty, !result.truncated, result.failure == nil {
            // A truncated or failed scan is not proof the rest is gone: keep the history.
            usage.prune(keeping: Set(result.entries.map(\.id)), roots: roots)
        }
        onChange?(.state)
        onChange?(.results)
    }
}
