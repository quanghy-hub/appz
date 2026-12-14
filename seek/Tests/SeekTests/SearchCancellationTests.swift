import Foundation
import Testing

/// Cancellation and supersession: dismissing the panel (or typing the next character) must
/// stop in-flight work and drop whatever that work still produces.
@MainActor
@Suite("Search cancellation")
struct SearchCancellationTests {
    private func makeFolderVM(
        defaults: UserDefaults,
        scanner: GatedFolderScanner,
        debounce: Duration = .milliseconds(40)
    ) -> SearchViewModel {
        SearchViewModel(
            usage: UsageStore(defaults: defaults),
            runningProvider: { [] },
            scanner: { [] },
            launcher: { _, completion in completion(nil) },
            folderScanner: { roots in await scanner.scan(roots) },
            folderRootsProvider: { [URL(fileURLWithPath: "/tmp", isDirectory: true)] },
            folderOpener: { @MainActor _ in },
            folderRevealer: { @MainActor _ in },
            pathPasteboardWriter: { @MainActor _ in },
            home: "/tmp",
            folderScanDebounce: debounce
        )
    }

    @Test func cancelScansDropsAnInFlightFolderScan() async throws {
        let suite = "seek.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let scanner = GatedFolderScanner()
        let vm = makeFolderVM(defaults: defaults, scanner: scanner)

        vm.query = "/rep"
        let started = await TestHelpers.eventually(timeout: 2.0) { scanner.started == 1 }
        #expect(started)
        #expect(vm.isFolderScanning)

        // The panel was dismissed while fd is still walking the tree.
        vm.cancelScans()
        #expect(!vm.isFolderScanning)
        scanner.release()

        let leaked = await TestHelpers.eventually(timeout: 0.5) {
            await MainActor.run { !vm.folderResults.isEmpty }
        }
        #expect(!leaked, "a cancelled scan must not publish its entries")
    }

    @Test func cancelScansCancelsAnInFlightRanking() async throws {
        let suite = "seek.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let idx = makeDefaultIndex()
        let gated = GatedSearchExecutor()
        let vm = SearchViewModel(
            usage: UsageStore(defaults: defaults),
            runningProvider: { [] },
            scanner: { idx },
            launcher: { _, completion in completion(nil) },
            executor: gated
        )

        vm.refreshIndex(force: true)
        let loaded = await TestHelpers.eventually(timeout: 2.0) {
            await MainActor.run { !vm.catalog.entries.isEmpty }
        }
        #expect(loaded)

        vm.query = "saf"
        let started = await TestHelpers.eventually(timeout: 2.0) { gated.started == 1 }
        #expect(started)

        vm.cancelScans()
        #expect(gated.cancelled == 1, "cancelling the scan must reach the executor")

        gated.release()
        let leaked = await TestHelpers.eventually(timeout: 0.5) {
            await MainActor.run { !vm.results.isEmpty }
        }
        #expect(!leaked, "a ranking cancelled mid-flight must not publish")
    }

    @Test func supersededKeystrokePublishesOnlyTheLatestRanking() async throws {
        let suite = "seek.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let idx = makeDefaultIndex()
        let gated = GatedSearchExecutor()
        let vm = SearchViewModel(
            usage: UsageStore(defaults: defaults),
            runningProvider: { [] },
            scanner: { idx },
            launcher: { _, completion in completion(nil) },
            executor: gated
        )

        vm.refreshIndex(force: true)
        let loaded = await TestHelpers.eventually(timeout: 2.0) {
            await MainActor.run { !vm.catalog.entries.isEmpty }
        }
        #expect(loaded)

        vm.query = "saf"
        let firstStarted = await TestHelpers.eventually(timeout: 2.0) { gated.started == 1 }
        #expect(firstStarted)

        // The next keystroke supersedes the first ranking while it is still off the actor.
        vm.query = "xco"
        let secondStarted = await TestHelpers.eventually(timeout: 2.0) { gated.started == 2 }
        #expect(secondStarted)

        gated.release()
        let ranked = await TestHelpers.eventually(timeout: 2.0) {
            await MainActor.run { vm.results.map(\.name) == ["Xcode"] }
        }
        #expect(ranked, "only the newest query may publish results")

        let settled = await TestHelpers.eventually(timeout: 0.3) {
            await MainActor.run { vm.results.map(\.name) != ["Xcode"] }
        }
        #expect(!settled, "the superseded ranking must never overwrite the newest one")
    }

    @Test func invalidateCooldownLetsTheNextPanelOpenRescan() async throws {
        let suite = "seek.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let counter = ScanCounter()
        let idx = makeDefaultIndex()
        let frozenDate = Date()
        let vm = SearchViewModel(
            usage: UsageStore(defaults: defaults),
            runningProvider: { [] },
            scanner: { await counter.inc(); return idx },
            launcher: { _, completion in completion(nil) },
            minRefreshInterval: 60,
            now: { frozenDate }
        )

        #expect(vm.refreshIndex(force: false))
        let firstScan = await TestHelpers.eventually(timeout: 2.0) {
            await MainActor.run { !vm.catalog.entries.isEmpty }
        }
        #expect(firstScan)
        #expect(vm.refreshIndex(force: false) == false, "inside the cooldown nothing restarts")

        // Panel shown again: apps installed while it was hidden must be picked up.
        vm.invalidateAppRefreshCooldown()
        #expect(vm.refreshIndex(force: false))
        let rescanned = await TestHelpers.eventually(timeout: 2.0) { await counter.value == 2 }
        #expect(rescanned)
    }
}
