import Foundation

/// Owns folder mode's scan lifecycle: typing debounce, single-flight guard, refresh cooldown
/// and the usage prune that follows a complete scan. Scanning itself is delegated to the
/// injected `FolderScanService` closure.
@MainActor
final class FolderScanCoordinator {
    /// Which published state changed, so the view model only re-ranks when it has to.
    enum Event: Equatable {
        case state
        case results
    }

    private let scanner: @Sendable ([URL]) async -> FolderScanResult
    private let rootsProvider: @MainActor () -> [URL]
    private let usage: UsageStore
    private let now: () -> Date
    private let minRefreshInterval: TimeInterval
    private let debouncer: SearchDebouncer

    private(set) var entries: [FolderEntry] = []
    private(set) var lastScanDate: Date?
    private(set) var isScanning = false
    private(set) var status: String?
    private(set) var unreadableRoots: [URL] = []
    private(set) var truncated = false

    var onChange: (@MainActor (Event) -> Void)?

    private var task: Task<Void, Never>?
    private var generation = 0

    init(
        scanner: @escaping @Sendable ([URL]) async -> FolderScanResult,
        rootsProvider: @escaping @MainActor () -> [URL],
        usage: UsageStore,
        now: @escaping () -> Date = { Date() },
        minRefreshInterval: TimeInterval = 10,
        debounce: Duration = .milliseconds(120)
    ) {
        self.scanner = scanner
        self.rootsProvider = rootsProvider
        self.usage = usage
        self.now = now
        self.minRefreshInterval = minRefreshInterval
        debouncer = SearchDebouncer(delay: debounce)
    }

    /// Starts a scan unless the in-flight guard or the cooldown swallows it.
    /// `force` (roots changed, explicit refresh) supersedes a running scan.
    @discardableResult
    func refresh(force: Bool = false) -> Bool {
        if isScanning {
            // Never stack a second scan on top of a running one: fd over the home directory
            // takes seconds and used to be started again on every keystroke.
            guard force else { return false }
            task?.cancel()
            task = nil
            isScanning = false
        }
        if !force, let last = lastScanDate, now().timeIntervalSince(last) < minRefreshInterval {
            return false
        }
        start()
        return true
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
        lastScanDate = nil
        refresh(force: true)
    }

    /// Drops the debounce and any in-flight scan (panel dismissed, app terminating).
    func cancel() {
        debouncer.cancel()
        task?.cancel()
        task = nil
        generation &+= 1
        guard isScanning else { return }
        isScanning = false
        onChange?(.state)
    }

    private func start() {
        debouncer.cancel()
        task?.cancel()
        generation &+= 1
        let generation = generation
        let roots = rootsProvider()
        isScanning = true
        unreadableRoots = []
        truncated = false
        onChange?(.state)
        task = Task { [weak self] in
            guard let self else { return }
            let result = await scanner(roots)
            guard !Task.isCancelled, self.generation == generation else { return }
            apply(result, roots: roots)
        }
    }

    private func apply(_ result: FolderScanResult, roots: [URL]) {
        isScanning = false
        entries = result.entries
        lastScanDate = now()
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
