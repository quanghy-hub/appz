import Foundation
import Testing

// MARK: - Running IDs Tests

@MainActor
@Suite("SearchViewModel runningIDs")
struct SearchViewModelRunningIDsTests {
    @Test func runningIDsPopulatedAfterReset() throws {
        let suite = "seek.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let running = makeDefaultRunning()
        let vm = makeVM(suiteName: suite, defaults: defaults, running: running)

        vm.reset()
        let expectedIDs = Set(running.map(\.id))
        #expect(vm.runningIDs == expectedIDs, "runningIDs must contain all running app ids after reset()")
    }

    @Test func runningIDsEmptyWhenProviderReturnsNothing() throws {
        let suite = "seek.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let vm = makeVM(suiteName: suite, defaults: defaults, running: [])
        vm.reset()
        #expect(vm.runningIDs.isEmpty, "runningIDs must be empty when provider returns nothing")
    }

    @Test func runningIDsContainRunningAppInIndex() throws {
        let suite = "seek.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        // Safari is both in the running list and the scan index
        let idx = makeDefaultIndex()
        let running = makeDefaultRunning() // includes Safari
        let vm = makeVM(suiteName: suite, defaults: defaults, idx: idx, running: running)

        vm.reset()
        vm.query = "saf"
        // runningIDs should still contain Safari's id even with an active query
        let safariID = AppEntry(
            name: "Safari", fileName: "Safari",
            url: URL(fileURLWithPath: "/Applications/Safari.app"),
            bundleID: "com.apple.Safari"
        ).id
        #expect(vm.runningIDs.contains(safariID), "Safari is running and must appear in runningIDs while typing")
    }

    @Test func runningIDsUpdatedAfterScanCompletes() async throws {
        let suite = "seek.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        // First reset: Finder + Safari running
        let running = makeDefaultRunning()
        let idx = makeDefaultIndex()
        let vm = makeVM(suiteName: suite, defaults: defaults, idx: idx, running: running)

        vm.reset()
        #expect(vm.runningIDs.count == 2)

        vm.refreshIndex(force: true)
        let done = await TestHelpers.eventually(timeout: 2.0) { await MainActor.run { !vm.catalog.entries.isEmpty } }
        #expect(done)
        // After scan completes runningIDs should still reflect the provider
        #expect(vm.runningIDs == Set(running.map(\.id)))
    }

    @Test func appThatStopsRunningDisappearsFromRunningIDsAfterReset() throws {
        let suite = "seek.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        var currentRunning = makeDefaultRunning() // Finder + Safari
        let vm = SearchViewModel(
            usage: UsageStore(defaults: defaults),
            runningProvider: { currentRunning },
            scanner: { [] },
            launcher: { _, completion in completion(nil) }
        )

        vm.reset()
        #expect(vm.runningIDs.count == 2)

        // Safari quits
        currentRunning = currentRunning.filter { $0.name != "Safari" }
        vm.reset()
        let safariID = AppEntry(
            name: "Safari", fileName: "Safari",
            url: URL(fileURLWithPath: "/Applications/Safari.app"),
            bundleID: "com.apple.Safari"
        ).id
        #expect(!vm.runningIDs.contains(safariID), "Safari stopped running; must not be in runningIDs after reset()")
        #expect(vm.runningIDs.count == 1)
    }
}
