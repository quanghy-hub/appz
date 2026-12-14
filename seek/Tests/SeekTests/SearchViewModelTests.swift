import Foundation
import Testing

// MARK: - Shared helpers

@MainActor
func makeDefaultRunning() -> [AppEntry] {
    [
        AppEntry(name: "Finder", fileName: "Finder", url: URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app"), bundleID: "com.apple.finder"),
        AppEntry(name: "Safari", fileName: "Safari", url: URL(fileURLWithPath: "/Applications/Safari.app"), bundleID: "com.apple.Safari")
    ]
}

func makeDefaultIndex() -> [AppEntry] {
    [
        AppEntry(name: "Xcode", fileName: "Xcode", url: URL(fileURLWithPath: "/Applications/Xcode.app"), bundleID: "com.apple.dt.Xcode"),
        AppEntry(name: "Safari", fileName: "Safari", url: URL(fileURLWithPath: "/Applications/Safari.app"), bundleID: "com.apple.Safari"),
        AppEntry(name: "Notes", fileName: "Notes", url: URL(fileURLWithPath: "/System/Applications/Notes.app"), bundleID: "com.apple.Notes")
    ]
}

@MainActor
func makeVM(
    suiteName _: String,
    defaults: UserDefaults,
    idx: [AppEntry] = [],
    running: [AppEntry]? = nil,
    launcher: (@MainActor (AppEntry, @escaping (Error?) -> Void) -> Void)? = nil
) -> SearchViewModel {
    let runApps = running ?? makeDefaultRunning()
    return SearchViewModel(
        usage: UsageStore(defaults: defaults),
        runningProvider: { runApps },
        scanner: { idx },
        launcher: launcher ?? { _, completion in completion(nil) }
    )
}

// MARK: - Browsing & Query Tests

@MainActor
@Suite("SearchViewModel browsing")
struct SearchViewModelBrowsingTests {
    @Test func resetShowsRunningApps() throws {
        let suite = "seek.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let vm = makeVM(suiteName: suite, defaults: defaults)

        vm.reset()
        #expect(vm.results.map(\.name) == ["Finder", "Safari"])
    }

    @Test func whitespaceQueryStillShowsRunningApps() throws {
        let suite = "seek.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let vm = makeVM(suiteName: suite, defaults: defaults)

        vm.query = "   "
        #expect(vm.results.map(\.name) == ["Finder", "Safari"])
    }

    @Test func browsingModeShowsRunningApps() throws {
        let suite = "seek.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let vm = makeVM(suiteName: suite, defaults: defaults)

        vm.query = "x"
        vm.query = ""
        #expect(vm.results.map(\.name) == ["Finder", "Safari"])
    }

    @Test func typedQueryReturnsEmptyWhenIndexNotLoaded() throws {
        let suite = "seek.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let vm = makeVM(suiteName: suite, defaults: defaults)

        vm.query = "saf"
        #expect(vm.results.isEmpty)
    }

    @Test func typedQueryUsesMatcherAfterIndexLoaded() async throws {
        let suite = "seek.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let idx = makeDefaultIndex()
        let vm = makeVM(suiteName: suite, defaults: defaults, idx: idx)

        vm.refreshIndex(force: true)
        let loaded = await TestHelpers.eventually(timeout: 2.0) { await MainActor.run { !vm.catalog.entries.isEmpty } }
        #expect(loaded)

        vm.query = "saf"
        let ranked = await TestHelpers.eventually(timeout: 2.0) {
            await MainActor.run { vm.results.map(\.name) == ["Safari"] }
        }
        #expect(ranked, "app ranking publishes off the main actor")
    }

    @Test func resetClearsQueryAndShowsRunning() throws {
        let suite = "seek.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let vm = makeVM(suiteName: suite, defaults: defaults)

        vm.query = "something"
        vm.reset()
        #expect(vm.query.isEmpty)
        #expect(vm.results.map(\.name) == ["Finder", "Safari"])
    }
}

// MARK: - Selection Tests

@MainActor
@Suite("SearchViewModel selection")
struct SearchViewModelSelectionTests {
    @Test func selectionClampsOnEmptyResults() throws {
        let suite = "seek.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let vm = makeVM(suiteName: suite, defaults: defaults)

        vm.query = "zzznomatch"
        #expect(vm.results.isEmpty)
        vm.moveSelection(by: 1)
        #expect(vm.selectedIndex == 0)
        vm.moveSelection(by: -1)
        #expect(vm.selectedIndex == 0)
    }

    @Test func selectionAtBothEnds() async throws {
        let suite = "seek.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let idx = makeDefaultIndex()
        let vm = makeVM(suiteName: suite, defaults: defaults, idx: idx)

        vm.refreshIndex(force: true)
        let loaded = await TestHelpers.eventually(timeout: 2.0) { await MainActor.run { !vm.catalog.entries.isEmpty } }
        #expect(loaded)

        vm.query = "s"
        let ranked = await TestHelpers.eventually(timeout: 2.0) {
            await MainActor.run { vm.results.count > 1 }
        }
        #expect(ranked)

        let last = vm.results.count - 1
        for _ in 0 ..< last {
            vm.moveSelection(by: 1)
        }
        #expect(vm.selectedIndex == last)
        vm.moveSelection(by: 1)
        #expect(vm.selectedIndex == last)

        for _ in 0 ..< last {
            vm.moveSelection(by: -1)
        }
        #expect(vm.selectedIndex == 0)
        vm.moveSelection(by: -1)
        #expect(vm.selectedIndex == 0)
    }

    @Test func selectionResetToZeroOnQueryChange() async throws {
        let suite = "seek.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let idx = makeDefaultIndex()
        let vm = makeVM(suiteName: suite, defaults: defaults, idx: idx)

        vm.refreshIndex(force: true)
        let loaded = await TestHelpers.eventually(timeout: 2.0) { await MainActor.run { !vm.catalog.entries.isEmpty } }
        #expect(loaded)

        vm.query = "s"
        let ranked = await TestHelpers.eventually(timeout: 2.0) {
            await MainActor.run { vm.results.count > 1 }
        }
        #expect(ranked)
        vm.moveSelection(by: 1)
        #expect(vm.selectedIndex == 1)
        vm.query = "x"
        #expect(vm.selectedIndex == 0)
    }
}

// MARK: - Launch Tests

@MainActor
@Suite("SearchViewModel launch")
struct SearchViewModelLaunchTests {
    @Test func confirmLaunchesSelectedEntryOnce() async throws {
        let suite = "seek.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        var launchedEntries: [AppEntry] = []
        var onLaunchedCount = 0
        let idx = makeDefaultIndex()

        let vm = SearchViewModel(
            usage: UsageStore(defaults: defaults),
            runningProvider: { [] },
            scanner: { idx },
            launcher: { entry, completion in
                launchedEntries.append(entry)
                completion(nil)
            }
        )
        vm.onLaunched = { onLaunchedCount += 1 }

        vm.refreshIndex(force: true)
        let loaded = await TestHelpers.eventually(timeout: 2.0) { await MainActor.run { !vm.catalog.entries.isEmpty } }
        #expect(loaded)

        vm.query = "xcode"
        let ranked = await TestHelpers.eventually(timeout: 2.0) {
            await MainActor.run { !vm.results.isEmpty }
        }
        #expect(ranked)
        vm.selectedIndex = 0
        vm.launchSelected()

        #expect(launchedEntries.count == 1)
        #expect(launchedEntries.first?.name == "Xcode")
        #expect(onLaunchedCount == 1)
    }

    @Test func launchRecordsUsage() throws {
        let suite = "seek.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let usageStore = UsageStore(defaults: defaults)
        let entry = makeDefaultIndex()[0]

        let vm = SearchViewModel(
            usage: usageStore,
            runningProvider: { [] },
            scanner: { [] },
            launcher: { _, completion in completion(nil) }
        )

        vm.launch(entry)
        #expect(usageStore.counts[entry.id] == 1)
        vm.launch(entry)
        #expect(usageStore.counts[entry.id] == 2)
    }

    @Test func launchFailureDoesNotRecordUsageAndSurfacesError() throws {
        let suite = "seek.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let usageStore = UsageStore(defaults: defaults)
        let entry = makeDefaultIndex()[0]

        let vm = SearchViewModel(
            usage: usageStore,
            runningProvider: { [] },
            scanner: { [] },
            launcher: { _, completion in
                completion(NSError(domain: "TestError", code: 1))
            }
        )

        vm.launch(entry)
        #expect(usageStore.counts[entry.id] == nil)
        #expect(vm.launchError != nil)
    }

    @Test func launchSelectedDoesNothingOnEmptyResults() throws {
        let suite = "seek.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        var launchedCount = 0
        let vm = SearchViewModel(
            usage: UsageStore(defaults: defaults),
            runningProvider: { [] },
            scanner: { [] },
            launcher: { _, _ in launchedCount += 1 }
        )

        vm.query = "zzz"
        #expect(vm.results.isEmpty)
        vm.launchSelected()
        #expect(launchedCount == 0)
    }
}

// MARK: - Refresh / Race / Cooldown Tests

@MainActor
@Suite("SearchViewModel refresh")
struct SearchViewModelRefreshTests {
    @Test func refreshIndexPrunesUninstalledApps() async throws {
        let suite = "seek.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let usageStore = UsageStore(defaults: defaults)
        let staleEntry = AppEntry(
            name: "Gone", fileName: "Gone",
            url: URL(fileURLWithPath: "/Applications/Gone.app"), bundleID: "com.gone"
        )
        usageStore.recordLaunch(staleEntry)
        #expect(usageStore.counts[staleEntry.id] == 1)

        let liveIndex = makeDefaultIndex()
        let vm = SearchViewModel(
            usage: usageStore,
            runningProvider: { [] },
            scanner: { liveIndex }
        )

        vm.refreshIndex(force: true)
        let done = await TestHelpers.eventually(timeout: 2.0) { await MainActor.run { !vm.catalog.entries.isEmpty } }
        #expect(done)
        #expect(usageStore.counts[staleEntry.id] == nil)
    }

    @Test func secondRefreshWinsRaceOverFirst() async throws {
        let suite = "seek.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let slowIndex = [AppEntry(name: "Slow", fileName: "Slow", url: URL(fileURLWithPath: "/Applications/Slow.app"), bundleID: "slow")]
        let fastIndex = [AppEntry(name: "Fast", fileName: "Fast", url: URL(fileURLWithPath: "/Applications/Fast.app"), bundleID: "fast")]

        // Gate: first scanner suspends here until we explicitly release it.
        let (gate, gateContinuation) = AsyncStream<Void>.makeStream()
        // Barrier: second scanner signals here when it completes.
        let (barrier, barrierContinuation) = AsyncStream<Void>.makeStream()

        let counter = ScanCounter()

        let vm = SearchViewModel(
            usage: UsageStore(defaults: defaults),
            runningProvider: { [] },
            scanner: {
                let call = await counter.value
                await counter.inc()
                if call == 0 {
                    // First scanner: block until released by test
                    for await _ in gate {
                        break
                    }
                    return slowIndex
                } else {
                    // Second scanner: complete immediately, then signal barrier
                    barrierContinuation.yield()
                    barrierContinuation.finish()
                    return fastIndex
                }
            }
        )

        // Start first scan (it will block on the gate)
        vm.refreshIndex(force: true)
        // Wait until the first scanner has started (counter becomes 1)
        let firstStarted = await TestHelpers.eventually(timeout: 2.0) { await counter.value >= 1 }
        #expect(firstStarted, "first scanner should have started")

        // Start second scan (it will complete and signal barrier)
        vm.refreshIndex(force: true)
        // Wait for second scanner to complete
        for await _ in barrier {
            break
        }

        // Now release the first scanner — it should be ignored since second already won
        gateContinuation.yield()
        gateContinuation.finish()

        let done = await TestHelpers.eventually(timeout: 3.0) { await MainActor.run { vm.catalog.entries.map(\.name) == ["Fast"] } }
        #expect(done)
        #expect(vm.catalog.entries.map(\.name) == ["Fast"])
    }

    @Test func refreshIndexSkipsWhenTooRecent() async throws {
        let suite = "seek.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let counter = ScanCounter()
        let idx = makeDefaultIndex()
        var fakeNow = Date()

        let vm = SearchViewModel(
            usage: UsageStore(defaults: defaults),
            runningProvider: { [] },
            scanner: { await counter.inc(); return idx },
            minRefreshInterval: 10,
            now: { fakeNow }
        )

        vm.refreshIndex(force: false)
        let done1 = await TestHelpers.eventually(timeout: 2.0) { await counter.value >= 1 }
        #expect(done1)

        fakeNow = fakeNow.addingTimeInterval(5)
        #expect(vm.refreshIndex(force: false) == false, "a scan inside the cooldown must be skipped")
        #expect(await counter.value == 1)

        fakeNow = fakeNow.addingTimeInterval(6)
        #expect(vm.refreshIndex(force: false) == true)
        let done2 = await TestHelpers.eventually(timeout: 2.0) { await counter.value >= 2 }
        #expect(done2)
    }

    @Test func forceRefreshIgnoresCooldown() async throws {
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
            minRefreshInterval: 10,
            now: { frozenDate }
        )

        vm.refreshIndex(force: true)
        let done1 = await TestHelpers.eventually(timeout: 2.0) { await counter.value >= 1 }
        #expect(done1)
        vm.refreshIndex(force: true)
        let done2 = await TestHelpers.eventually(timeout: 2.0) { await counter.value >= 2 }
        #expect(done2)
    }
}
