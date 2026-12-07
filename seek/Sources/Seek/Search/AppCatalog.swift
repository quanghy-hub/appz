import Foundation

/// Owns the app index: the (blocking) scan, its cached result and the refresh cooldown.
@MainActor
final class AppCatalog {
    private let scanner: @Sendable () async -> [AppEntry]
    private let usage: UsageStore
    private let now: () -> Date
    private let minRefreshInterval: TimeInterval
    private let scanRoots: [URL]

    private(set) var entries: [AppEntry] = []
    /// Time of the last completed scan; `nil` disables the cooldown (see `invalidateCooldown`).
    private(set) var lastScanDate: Date?
    /// True while the app scan is in flight so the panel can show progress instead of an empty list.
    private(set) var isScanning = false

    /// Called on the main actor after a scan superseded nothing and `entries` changed.
    var onUpdate: (@MainActor () -> Void)?

    private var task: Task<Void, Never>?
    private var generation = 0

    init(
        scanner: @escaping @Sendable () async -> [AppEntry],
        usage: UsageStore,
        now: @escaping () -> Date = { Date() },
        minRefreshInterval: TimeInterval = 10,
        scanRoots: [URL] = AppScanner.defaultRoots
    ) {
        self.scanner = scanner
        self.usage = usage
        self.now = now
        self.minRefreshInterval = minRefreshInterval
        self.scanRoots = scanRoots
    }

    /// Starts a scan unless one already ran within `minRefreshInterval` (and `force` is false).
    /// A new scan supersedes the previous one: the older task is cancelled and its result is
    /// rejected by generation.
    @discardableResult
    func refresh(force: Bool = false) -> Bool {
        if !force, let last = lastScanDate, now().timeIntervalSince(last) < minRefreshInterval {
            return false
        }
        task?.cancel()
        generation &+= 1
        isScanning = true
        let generation = generation
        task = Task { [weak self] in
            guard let self else { return }
            let found = await scanner()
            guard !Task.isCancelled, self.generation == generation else { return }
            apply(found)
        }
        return true
    }

    /// Drops the cooldown so apps installed while the panel was hidden show up on the next
    /// opening instead of up to `minRefreshInterval` later.
    func invalidateCooldown() {
        lastScanDate = nil
    }

    /// Cancels the in-flight scan; its result is discarded.
    func cancel() {
        task?.cancel()
        task = nil
        generation &+= 1
        isScanning = false
    }

    private func apply(_ found: [AppEntry]) {
        isScanning = false
        entries = found
        lastScanDate = now()
        if !found.isEmpty {
            // Entries under a currently unmounted root are kept for a grace period.
            usage.prune(keeping: Set(found.map(\.id)), roots: scanRoots)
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
        await executor.run { AppScanner.scan(roots: roots) }
    }
}
