import Foundation
import Testing

@Suite("RecentStore")
struct RecentStoreTests {
    @Test @MainActor
    func recordPreservesMostRecentFirstOrder() throws {
        let suite = "seek.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = RecentStore(defaults: defaults, key: "test.recent")
        store.record("/Applications/Safari.app")
        store.record("/Applications/Notes.app")
        store.record("/Applications/Xcode.app")

        #expect(store.paths == [
            "/Applications/Xcode.app",
            "/Applications/Notes.app",
            "/Applications/Safari.app"
        ])
    }

    @Test @MainActor
    func recordDedupesAndMovesToFront() throws {
        let suite = "seek.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = RecentStore(defaults: defaults, key: "test.recent")
        store.record("/Applications/Safari.app")
        store.record("/Applications/Notes.app")
        store.record("/Applications/Safari.app")

        #expect(store.paths == [
            "/Applications/Safari.app",
            "/Applications/Notes.app"
        ])
        #expect(store.paths.count == 2)
    }

    @Test @MainActor
    func recordCapsAt50Items() throws {
        let suite = "seek.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = RecentStore(defaults: defaults, key: "test.recent")
        for i in 1 ... 60 {
            store.record("/Applications/App\(i).app")
        }

        #expect(store.paths.count == 50)
        #expect(store.paths.first == "/Applications/App60.app")
        #expect(store.paths.last == "/Applications/App11.app")
        #expect(!store.paths.contains("/Applications/App10.app"))
    }

    @Test @MainActor
    func persistenceAcrossInstances() throws {
        let suite = "seek.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let key = "test.recent"
        let store1 = RecentStore(defaults: defaults, key: key)
        store1.record("/Applications/A.app")
        store1.record("/Applications/B.app")
        store1.record("/Applications/C.app")

        let store2 = RecentStore(defaults: defaults, key: key)
        #expect(store2.paths == [
            "/Applications/C.app",
            "/Applications/B.app",
            "/Applications/A.app"
        ])
    }

    @Test @MainActor
    func ignoresEmptyPath() throws {
        let suite = "seek.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = RecentStore(defaults: defaults, key: "test.recent")
        store.record("")
        #expect(store.paths.isEmpty)
    }
}
