import Foundation
import Testing

@Suite("UsageStore Prune")
struct UsageStorePruneTests {
    @Test @MainActor
    func pruneDropsUninstalledApps() throws {
        let suite = "seek.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = UsageStore(defaults: defaults)
        let safari = AppEntry(name: "Safari", fileName: "Safari", url: URL(fileURLWithPath: "/Applications/Safari.app"), bundleID: "com.apple.Safari")
        let notes = AppEntry(name: "Notes", fileName: "Notes", url: URL(fileURLWithPath: "/Applications/Notes.app"), bundleID: "com.apple.Notes")

        store.recordLaunch(safari)
        store.recordLaunch(notes)
        #expect(store.counts.count == 2)

        // Prune: only Safari is still installed
        store.prune(keeping: Set([safari.id]))
        #expect(store.counts[safari.id] == 1)
        #expect(store.counts[notes.id] == nil)
        #expect(store.counts.count == 1)
    }

    @Test @MainActor
    func prunePersistsToDisk() throws {
        let suite = "seek.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = UsageStore(defaults: defaults)
        let safari = AppEntry(name: "Safari", fileName: "Safari", url: URL(fileURLWithPath: "/Applications/Safari.app"), bundleID: "com.apple.Safari")
        let notes = AppEntry(name: "Notes", fileName: "Notes", url: URL(fileURLWithPath: "/Applications/Notes.app"), bundleID: "com.apple.Notes")

        store.recordLaunch(safari)
        store.recordLaunch(notes)
        store.prune(keeping: Set([safari.id]))

        let reloaded = UsageStore(defaults: defaults)
        #expect(reloaded.counts[safari.id] == 1)
        #expect(reloaded.counts[notes.id] == nil)
    }

    @Test @MainActor
    func pruneWithEmptySetClearsAll() throws {
        let suite = "seek.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = UsageStore(defaults: defaults)
        let safari = AppEntry(name: "Safari", fileName: "Safari", url: URL(fileURLWithPath: "/Applications/Safari.app"), bundleID: "com.apple.Safari")

        store.recordLaunch(safari)
        store.prune(keeping: Set())
        #expect(store.counts.isEmpty)
    }

    @Test @MainActor
    func pruneWithAllKeepedIsNoop() throws {
        let suite = "seek.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = UsageStore(defaults: defaults)
        let safari = AppEntry(name: "Safari", fileName: "Safari", url: URL(fileURLWithPath: "/Applications/Safari.app"), bundleID: "com.apple.Safari")

        store.recordLaunch(safari)
        let countBefore = store.counts.count
        store.prune(keeping: Set([safari.id]))
        #expect(store.counts.count == countBefore)
        #expect(store.counts[safari.id] == 1)
    }
}
