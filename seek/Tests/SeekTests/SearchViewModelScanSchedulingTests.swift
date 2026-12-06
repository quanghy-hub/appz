import Foundation
import Testing

/// Folder-scan debouncing and the "one scan at a time" guard.
@MainActor
@Suite("SearchViewModel folder scan scheduling")
struct SearchViewModelScanSchedulingTests {
    /// A scanner whose invocations are counted and which can be held open.
    private final class GatedFolderScanner: @unchecked Sendable {
        private let lock = NSLock()
        private var startedCount = 0
        private var waiters: [CheckedContinuation<Void, Never>] = []

        /// Synchronous helper so `lock()/unlock()` never appear in an async context.
        private func locked<T>(_ body: () -> T) -> T {
            lock.lock()
            defer { lock.unlock() }
            return body()
        }

        var started: Int {
            locked { startedCount }
        }

        func scan(_: [URL]) async -> FolderScanResult {
            locked { startedCount += 1 }
            await withCheckedContinuation { continuation in
                locked { waiters.append(continuation) }
            }
            return FolderScanResult(
                entries: [FolderEntry(name: "repo", url: URL(fileURLWithPath: "/tmp/repo"))],
                truncated: false,
                unreadableRoots: []
            )
        }

        func release() {
            let pending = locked { () -> [CheckedContinuation<Void, Never>] in
                let pending = waiters
                waiters = []
                return pending
            }
            for continuation in pending {
                continuation.resume()
            }
        }
    }

    private func makeVM(
        defaults: UserDefaults,
        scanner: @escaping @Sendable ([URL]) async -> FolderScanResult,
        debounce: Duration = .milliseconds(60)
    ) -> SearchViewModel {
        SearchViewModel(
            usage: UsageStore(defaults: defaults),
            runningProvider: { [] },
            scanner: { [] },
            launcher: { _, completion in completion(nil) },
            folderScanner: scanner,
            folderRootsProvider: { [URL(fileURLWithPath: "/tmp", isDirectory: true)] },
            folderOpener: { @MainActor _ in },
            folderRevealer: { @MainActor _ in },
            pathPasteboardWriter: { @MainActor _ in },
            home: "/tmp",
            folderScanDebounce: debounce
        )
    }

    @Test func typingStormIssuesASingleScan() async throws {
        let suite = "seek.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let gated = GatedFolderScanner()
        let vm = makeVM(defaults: defaults, scanner: { roots in await gated.scan(roots) })

        // Four keystrokes inside the debounce window: only the last one may start a scan.
        vm.query = "/"
        vm.query = "/r"
        vm.query = "/re"
        vm.query = "/rep"

        let started = await TestHelpers.eventually(timeout: 2.0) { gated.started == 1 }
        #expect(started)
        #expect(vm.isFolderScanning)

        // More keystrokes while the scan is in flight must not start a second one.
        vm.query = "/repo"
        vm.query = "/repos"
        let startedAgain = await TestHelpers.eventually(timeout: 0.5) { gated.started > 1 }
        #expect(!startedAgain, "the in-flight guard must swallow keystroke scans")
        #expect(gated.started == 1)
        #expect(vm.isFolderScanning)

        gated.release()
        let finished = await TestHelpers.eventually(timeout: 2.0) {
            await MainActor.run { !vm.isFolderScanning }
        }
        #expect(finished)
        vm.query = "/repo"
        let ranked = await TestHelpers.eventually(timeout: 2.0) {
            await MainActor.run { vm.folderResults.map(\.name) == ["repo"] }
        }
        #expect(ranked)
        #expect(gated.started == 1, "no scan may be started by keystrokes after the first one finished")
    }

    @Test func forceRefreshCancelsTheRunningScanAndStartsANewOne() async throws {
        let suite = "seek.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let gated = GatedFolderScanner()
        let vm = makeVM(defaults: defaults, scanner: { roots in await gated.scan(roots) })

        vm.query = "/"
        let started = await TestHelpers.eventually(timeout: 2.0) { gated.started == 1 }
        #expect(started)

        // The in-flight scan is superseded (e.g. the roots changed).
        #expect(vm.refreshFolderIndex(force: true))
        let restarted = await TestHelpers.eventually(timeout: 2.0) { gated.started == 2 }
        #expect(restarted)

        gated.release()
        vm.cancelScans()
        #expect(!vm.isFolderScanning, "cancelScans must clear the in-flight marker")
    }

    @Test func cancelScansStopsDebouncedScan() async throws {
        let suite = "seek.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let counter = ScanCounter()
        let vm = makeVM(defaults: defaults, scanner: { _ in
            await counter.inc()
            return FolderScanResult(entries: [], truncated: false, unreadableRoots: [])
        }, debounce: .milliseconds(120))

        vm.query = "/re"
        vm.cancelScans()
        let scanned = await TestHelpers.eventually(timeout: 0.5) { await counter.value > 0 }
        #expect(!scanned, "a cancelled debounce must not scan")
    }

    @Test func timeoutStatusIsPublishedForTheUI() async throws {
        let suite = "seek.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let vm = makeVM(defaults: defaults, scanner: { _ in
            FolderScanResult(
                entries: [FolderEntry(name: "repo", url: URL(fileURLWithPath: "/tmp/repo"))],
                truncated: false,
                unreadableRoots: [],
                failure: .timedOut
            )
        })

        vm.query = "/repo"
        let shown = await TestHelpers.eventually(timeout: 2.0) {
            await MainActor.run { vm.folderScanStatus != nil }
        }
        #expect(shown)
        #expect(vm.folderScanStatus == FolderScanFailure.timedOut.userMessage)
        let ranked = await TestHelpers.eventually(timeout: 2.0) {
            await MainActor.run { vm.folderResults.map(\.name) == ["repo"] }
        }
        #expect(ranked, "partial results stay visible")
    }

    @Test func scanningFlagCoolsDownAfterCompletion() async throws {
        let suite = "seek.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let counter = ScanCounter()
        let vm = makeVM(defaults: defaults, scanner: { _ in
            await counter.inc()
            return FolderScanResult(entries: [], truncated: false, unreadableRoots: [])
        })

        #expect(vm.refreshFolderIndex(force: false))
        let done = await TestHelpers.eventually(timeout: 2.0) {
            if await counter.value < 1 {
                return false
            }
            return await MainActor.run { !vm.isFolderScanning }
        }
        #expect(done)
        // Inside the cooldown nothing new starts.
        #expect(vm.refreshFolderIndex(force: false) == false)
        let rescanned = await TestHelpers.eventually(timeout: 0.4) { await counter.value > 1 }
        #expect(!rescanned)
        #expect(await counter.value == 1)
    }
}

@MainActor
@Suite("SearchDebouncer")
struct SearchDebouncerTests {
    @Test func coalescesRapidSchedules() async {
        let debouncer = SearchDebouncer(delay: .milliseconds(50))
        let counter = ScanCounter()
        for _ in 0 ..< 5 {
            debouncer.schedule { Task { await counter.inc() } }
        }
        #expect(debouncer.isPending)
        let fired = await TestHelpers.eventually(timeout: 1.0) { await counter.value == 1 }
        #expect(fired)
        let duplicated = await TestHelpers.eventually(timeout: 0.2) { await counter.value > 1 }
        #expect(!duplicated)
        #expect(await counter.value == 1)
    }

    @Test func cancelPreventsTheAction() async {
        let debouncer = SearchDebouncer(delay: .milliseconds(50))
        let counter = ScanCounter()
        debouncer.schedule { Task { await counter.inc() } }
        debouncer.cancel()
        #expect(!debouncer.isPending)
        let fired = await TestHelpers.eventually(timeout: 0.4) { await counter.value > 0 }
        #expect(!fired)
        #expect(await counter.value == 0)
    }
}
