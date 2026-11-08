import Foundation
import Testing

// MARK: - refreshIndex updates app results when query is active

@MainActor
@Suite("SearchViewModel refreshIndex with query")
struct SearchVMRefreshIndexQueryTests {
    @Test func refreshIndexUpdatesResultsWhenQueryIsSet() async throws {
        let name = "seek.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }

        let idx = [
            AppEntry(
                name: "Safari",
                fileName: "Safari",
                url: URL(fileURLWithPath: "/Applications/Safari.app"),
                bundleID: "com.apple.Safari"
            )
        ]
        var o: [URL] = [], r: [URL] = [], p: [String] = []
        let vm = SearchViewModel(
            usage: UsageStore(defaults: defaults),
            runningProvider: { [] },
            scanner: { idx },
            launcher: { _, c in c(nil) },
            folderScanner: { _ in FolderScanResult(entries: [], truncated: false, unreadableRoots: []) },
            folderRootsProvider: { [] },
            folderOpener: { @MainActor u in o.append(u) },
            folderRevealer: { @MainActor u in r.append(u) },
            pathPasteboardWriter: { @MainActor s in p.append(s) },
            home: "/Users/testuser"
        )

        // Set query first so the task closure hits the !isFolderMode results update path
        vm.query = "saf"
        vm.refreshIndex(force: true)
        let loaded = await TestHelpers.eventually(timeout: 2.0) {
            await MainActor.run { !vm.results.isEmpty }
        }
        #expect(loaded)
        #expect(vm.results.map(\.name).contains("Safari"))
    }
}

// MARK: - Folder index refresh

@MainActor
@Suite("SearchViewModel folderIndex refresh")
struct SearchViewModelFolderIndexRefreshTests {
    @Test func refreshFolderIndexReturnsTrueOnFirstCall() throws {
        let name = "seek.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }

        let vm = makeFolderVM(defaults: defaults, opened: URLCapture(), revealed: URLCapture(), pasted: StringCapture())
        #expect(vm.refreshFolderIndex(force: true))
    }

    @Test func refreshFolderIndexHasCooldown() async throws {
        let name = "seek.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }

        var fakeNow = Date()
        let vm = SearchViewModel(
            usage: UsageStore(defaults: defaults),
            runningProvider: { [] },
            scanner: { [] },
            launcher: { _, c in c(nil) },
            minRefreshInterval: 10,
            now: { fakeNow },
            folderScanner: { _ in
                FolderScanResult(entries: [], truncated: false, unreadableRoots: [])
            },
            folderRootsProvider: { [] },
            folderOpener: { @MainActor _ in },
            folderRevealer: { @MainActor _ in },
            pathPasteboardWriter: { @MainActor _ in },
            home: "/Users/testuser",
            folderRefreshInterval: 10
        )

        vm.refreshFolderIndex(force: true)
        let done = await TestHelpers.eventually(timeout: 2.0) {
            await MainActor.run { vm.lastFolderScanDateForTest != nil }
        }
        #expect(done)

        fakeNow = fakeNow.addingTimeInterval(5)
        #expect(vm.refreshFolderIndex(force: false) == false)

        fakeNow = fakeNow.addingTimeInterval(6)
        #expect(vm.refreshFolderIndex(force: false) == true)
    }

    @Test func foldersRootsChangedForcesRescan() async throws {
        let name = "seek.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }

        let counter = ScanCounter()
        let vm = SearchViewModel(
            usage: UsageStore(defaults: defaults),
            runningProvider: { [] },
            scanner: { [] },
            launcher: { _, c in c(nil) },
            folderScanner: { _ in
                await counter.inc()
                return FolderScanResult(entries: [], truncated: false, unreadableRoots: [])
            },
            folderRootsProvider: { [] },
            folderOpener: { @MainActor _ in },
            folderRevealer: { @MainActor _ in },
            pathPasteboardWriter: { @MainActor _ in },
            home: "/Users/testuser"
        )

        vm.refreshFolderIndex(force: true)
        let done1 = await TestHelpers.eventually(timeout: 2.0) { await counter.value >= 1 }
        #expect(done1)

        vm.foldersRootsChanged()
        let done2 = await TestHelpers.eventually(timeout: 2.0) { await counter.value >= 2 }
        #expect(done2)
    }
}
