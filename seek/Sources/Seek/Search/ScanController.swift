import Foundation

/// Shared scan lifecycle for `AppCatalog` and `FolderScanCoordinator`: single-flight
/// guard, refresh cooldown, generation-based superseding and cancellation.
///
/// The owner keeps its domain state (entries, status…) and applies finished results via
/// `onResult`; this type only owns *when* a scan runs.
@MainActor
final class ScanController<Result> {
    private let scanner: @Sendable ([URL]) async -> Result
    private let rootsProvider: @MainActor () -> [URL]
    private let now: () -> Date
    private let minRefreshInterval: TimeInterval
    /// `true`: a non-forced refresh may supersede a running scan (app catalog);
    /// `false`: a running scan swallows non-forced refreshes (folder coordinator).
    private let supersedesWhenScanning: Bool

    private(set) var lastScanDate: Date?
    private(set) var isScanning = false

    /// Hook run at the start of every scan, before `onStateChange` (e.g. clear stale status).
    var beforeStart: (@MainActor () -> Void)?
    /// Called when `isScanning` flips (scan started, finished via cancel).
    var onStateChange: (@MainActor () -> Void)?
    /// Called with a finished result; `lastScanDate` is already recorded by then.
    var onResult: (@MainActor (Result, [URL]) -> Void)?
    /// When `true` for a result, that result is a failure: it must not stamp
    /// `lastScanDate`, so the cooldown does not block an immediate retry.
    var isFailureResult: (@MainActor (Result) -> Bool)?

    private var task: Task<Void, Never>?
    private var generation = 0

    init(
        scanner: @escaping @Sendable ([URL]) async -> Result,
        rootsProvider: @escaping @MainActor () -> [URL],
        now: @escaping () -> Date = { Date() },
        minRefreshInterval: TimeInterval = SearchTuning.minRefreshInterval,
        supersedesWhenScanning: Bool
    ) {
        self.scanner = scanner
        self.rootsProvider = rootsProvider
        self.now = now
        self.minRefreshInterval = minRefreshInterval
        self.supersedesWhenScanning = supersedesWhenScanning
    }

    /// Starts a scan unless the in-flight guard or the cooldown swallows it.
    @discardableResult
    func refresh(force: Bool = false) -> Bool {
        if isScanning, !force, !supersedesWhenScanning {
            // Never stack a second scan on top of a running one.
            return false
        }
        if !force, let last = lastScanDate, now().timeIntervalSince(last) < minRefreshInterval {
            return false
        }
        start()
        return true
    }

    /// Drops the cooldown so the next non-forced refresh runs immediately.
    func invalidateCooldown() {
        lastScanDate = nil
    }

    /// Cancels the in-flight scan; its result is discarded.
    func cancel() {
        task?.cancel()
        task = nil
        generation &+= 1
        guard isScanning else { return }
        isScanning = false
        onStateChange?()
    }

    private func start() {
        beforeStart?()
        task?.cancel()
        generation &+= 1
        let generation = generation
        let roots = rootsProvider()
        isScanning = true
        onStateChange?()
        task = Task { [weak self] in
            guard let self else { return }
            let result = await scanner(roots)
            guard !Task.isCancelled, self.generation == generation else { return }
            finish(result, roots: roots)
        }
    }

    private func finish(_ result: Result, roots: [URL]) {
        isScanning = false
        if isFailureResult?(result) != true {
            lastScanDate = now()
        }
        onResult?(result, roots)
    }
}
