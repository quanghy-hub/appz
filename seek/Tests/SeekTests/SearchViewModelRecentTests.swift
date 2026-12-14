import Foundation
import Testing

@MainActor
@Suite("SearchViewModel Recent Apps")
struct SearchViewModelRecentAppsTests {
    @Test func emptyQueryShowsRecentAppsBeforeRunningAppsWithDedupe() async throws {
        let suite = "seek.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let appA = AppEntry(
            name: "App A",
            fileName: "App A",
            url: URL(fileURLWithPath: "/Applications/AppA.app"),
            bundleID: "com.test.appA"
        )
        let appB = AppEntry(
            name: "App B",
            fileName: "App B",
            url: URL(fileURLWithPath: "/Applications/AppB.app"),
            bundleID: "com.test.appB"
        )
        let appC = AppEntry(
            name: "App C",
            fileName: "App C",
            url: URL(fileURLWithPath: "/Applications/AppC.app"),
            bundleID: "com.test.appC"
        )

        let usage = UsageStore(defaults: defaults)
        let recentApps = RecentStore(defaults: defaults, key: "seek.recentApps")
        recentApps.record(appB.url.path)

        let vm = SearchViewModel(
            usage: usage,
            runningProvider: { [appA, appB] },
            scanner: { [appA, appB, appC] },
            launcher: { _, completion in completion(nil) },
            recentApps: recentApps
        )

        vm.refreshIndex(force: true)
        let loaded = await TestHelpers.eventually(timeout: 2.0) {
            await MainActor.run { !vm.catalog.entries.isEmpty }
        }
        #expect(loaded)

        // Browsing with App B recent and App A, App B running: running first
        #expect(vm.results.map(\.name) == ["App A", "App B"])
        // App B was deduplicated (not listed twice)
        #expect(vm.results.count == 2)
        // Running IDs contains both running apps so the green dot is intact
        #expect(vm.runningIDs.contains(appA.id))
        #expect(vm.runningIDs.contains(appB.id))
    }

    @Test func emptyQuerySkipsNonExistentRecentPaths() throws {
        let suite = "seek.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let appA = AppEntry(
            name: "App A",
            fileName: "App A",
            url: URL(fileURLWithPath: "/Applications/AppA.app"),
            bundleID: "com.test.appA"
        )

        let usage = UsageStore(defaults: defaults)
        let recentApps = RecentStore(defaults: defaults, key: "seek.recentApps")
        recentApps.record("/non/existent/ghost.app")

        let vm = SearchViewModel(
            usage: usage,
            runningProvider: { [appA] },
            scanner: { [appA] },
            launcher: { _, completion in completion(nil) },
            recentApps: recentApps
        )

        vm.reset()
        #expect(vm.results.map(\.name) == ["App A"])
    }

    @Test func emptyQueryResolvesExistingDiskFileWhenEntriesNotScanned() throws {
        let suite = "seek.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let tempDir = FileManager.default.temporaryDirectory
        let fakeAppURL = tempDir.appendingPathComponent("SeekMockProbe.app")
        try FileManager.default.createDirectory(at: fakeAppURL, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: fakeAppURL) }

        let usage = UsageStore(defaults: defaults)
        let recentApps = RecentStore(defaults: defaults, key: "seek.recentApps")
        recentApps.record(fakeAppURL.path)

        let vm = SearchViewModel(
            usage: usage,
            runningProvider: { [] },
            scanner: { [] },
            launcher: { _, completion in completion(nil) },
            recentApps: recentApps
        )

        vm.reset()
        #expect(vm.results.count == 1)
        #expect(vm.results.first?.fileName == "SeekMockProbe")
    }

    @Test func refreshIndexRecomputesBrowsingResults() async throws {
        let suite = "seek.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let appA = AppEntry(
            name: "App Scanned",
            fileName: "AppScanned",
            url: URL(fileURLWithPath: "/Applications/AppScanned.app"),
            bundleID: "com.test.scanned"
        )

        let usage = UsageStore(defaults: defaults)
        let recentApps = RecentStore(defaults: defaults, key: "seek.recentApps")
        recentApps.record(appA.url.path)

        let vm = SearchViewModel(
            usage: usage,
            runningProvider: { [] },
            scanner: { [appA] },
            launcher: { _, completion in completion(nil) },
            recentApps: recentApps
        )

        vm.reset()
        #expect(vm.results.isEmpty) // Not on disk and entries empty yet

        vm.refreshIndex(force: true)
        let recomputed = await TestHelpers.eventually(timeout: 2.0) {
            await MainActor.run { vm.results.count == 1 }
        }
        #expect(recomputed)
        #expect(vm.results.first?.name == "App Scanned")
    }

    @Test func launchRecordsAppPathInRecentStore() throws {
        let suite = "seek.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let appA = AppEntry(
            name: "App A",
            fileName: "App A",
            url: URL(fileURLWithPath: "/Applications/AppA.app"),
            bundleID: "com.test.appA"
        )

        let usage = UsageStore(defaults: defaults)
        let recentApps = RecentStore(defaults: defaults, key: "seek.recentApps")
        let vm = SearchViewModel(
            usage: usage,
            runningProvider: { [] },
            scanner: { [appA] },
            launcher: { _, completion in completion(nil) },
            recentApps: recentApps
        )

        vm.launch(appA)
        #expect(recentApps.paths == [appA.url.path])
        #expect(usage.counts[appA.id] == 1)
    }

    @Test func typedQueryReturnsMoreThan8AppResults() async throws {
        let suite = "seek.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        var allIndex: [AppEntry] = []
        for i in 1 ... 20 {
            allIndex.append(AppEntry(
                name: "Productivity App \(i)",
                fileName: "ProductivityApp\(i)",
                url: URL(fileURLWithPath: "/Applications/ProductivityApp\(i).app"),
                bundleID: "com.test.prod\(i)"
            ))
        }
        let capturedIndex = allIndex

        let vm = SearchViewModel(
            usage: UsageStore(defaults: defaults),
            runningProvider: { [] },
            scanner: { capturedIndex },
            launcher: { _, completion in completion(nil) }
        )

        vm.refreshIndex(force: true)
        let loaded = await TestHelpers.eventually(timeout: 2.0) {
            await MainActor.run { !vm.catalog.entries.isEmpty }
        }
        #expect(loaded)

        vm.query = "productivity"
        let ranked = await TestHelpers.eventually(timeout: 2.0) {
            await MainActor.run { vm.results.count == 20 }
        }
        #expect(ranked)
        #expect(vm.results.count > 8)
    }
}

@MainActor
@Suite("SearchViewModel Recent Folders")
struct SearchViewModelRecentFoldersTests {
    @Test func slashEmptyNeedleShowsRecentFirstThenCountSorted() async throws {
        let suite = "seek.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let folder1 = FolderEntry(name: "f1", url: URL(fileURLWithPath: "/Users/testuser/f1"))
        let folder2 = FolderEntry(name: "f2", url: URL(fileURLWithPath: "/Users/testuser/f2"))
        let folder3 = FolderEntry(name: "f3", url: URL(fileURLWithPath: "/Users/testuser/f3"))

        let usage = UsageStore(defaults: defaults)
        let folderUsage = UsageStore(defaults: defaults, key: "seek.folderUsage")
        let recentFolders = RecentStore(defaults: defaults, key: "seek.recentFolders")

        // Usage counts: folder1 = 10, folder2 = 5, folder3 = 1
        let app1 = AppEntry(name: "f1", fileName: "f1", url: folder1.url, bundleID: nil)
        let app2 = AppEntry(name: "f2", fileName: "f2", url: folder2.url, bundleID: nil)
        let app3 = AppEntry(name: "f3", fileName: "f3", url: folder3.url, bundleID: nil)
        for _ in 0 ..< 10 {
            folderUsage.recordLaunch(app1)
        }
        for _ in 0 ..< 5 {
            folderUsage.recordLaunch(app2)
        }
        folderUsage.recordLaunch(app3)

        // Recent has folder3
        recentFolders.record(folder3.url.path)

        let opened = URLCapture()
        let revealed = URLCapture()
        let pasted = StringCapture()

        let customVM = SearchViewModel(
            usage: usage,
            runningProvider: { [] },
            scanner: { [] },
            launcher: { _, completion in completion(nil) },
            folderScanner: { _ in FolderScanResult(entries: [folder1, folder2, folder3], truncated: false, unreadableRoots: []) },
            folderRootsProvider: { [] },
            folderOpener: { opened.values.append($0) },
            folderRevealer: { revealed.values.append($0) },
            pathPasteboardWriter: { pasted.values.append($0) },
            home: "/Users/testuser",
            folderUsage: folderUsage,
            recentFolders: recentFolders
        )

        customVM.query = "/"
        let loaded = await TestHelpers.eventually(timeout: 2.0) {
            await MainActor.run { !customVM.folderResults.isEmpty }
        }
        #expect(loaded)

        #expect(customVM.folderResults.map(\.name) == ["f3", "f1", "f2"])
        #expect(customVM.folderResults.count == 3)
    }

    @Test func slashEmptyNeedleShowsHistoryBeforeScanFinishes() throws {
        let suite = "seek.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let tempDir = FileManager.default.temporaryDirectory
        let probeDir = tempDir.appendingPathComponent("SeekFolderProbe_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: probeDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: probeDir) }

        let usage = UsageStore(defaults: defaults)
        let recentFolders = RecentStore(defaults: defaults, key: "seek.recentFolders")
        recentFolders.record(probeDir.path)

        let vm = SearchViewModel(
            usage: usage,
            runningProvider: { [] },
            scanner: { [] },
            launcher: { _, completion in completion(nil) },
            folderScanner: { _ in
                // The scan task has not run yet when the assertion below executes.
                FolderScanResult(entries: [], truncated: false, unreadableRoots: [])
            },
            folderRootsProvider: { [] },
            home: "/Users/testuser",
            recentFolders: recentFolders
        )

        vm.query = "/"
        #expect(vm.folderResults.count == 1)
        #expect(vm.folderResults.first?.url.path == probeDir.path)
        #expect(vm.folderResults.first?.isDirectory == true)
    }

    @Test func slashEmptyNeedleCapsAt100() async throws {
        let suite = "seek.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        var allEntries: [FolderEntry] = []
        let usage = UsageStore(defaults: defaults)
        let folderUsage = UsageStore(defaults: defaults, key: "seek.folderUsage")

        for i in 1 ... 120 {
            let entry = FolderEntry(name: "folder\(i)", url: URL(fileURLWithPath: "/tmp/folder\(i)"))
            allEntries.append(entry)
            let app = AppEntry(name: entry.name, fileName: entry.name, url: entry.url, bundleID: nil)
            folderUsage.recordLaunch(app)
        }
        let capturedEntries = allEntries

        let vm = SearchViewModel(
            usage: usage,
            runningProvider: { [] },
            scanner: { [] },
            launcher: { _, completion in completion(nil) },
            folderScanner: { _ in FolderScanResult(entries: capturedEntries, truncated: false, unreadableRoots: []) },
            folderRootsProvider: { [] },
            home: "/Users/testuser",
            folderUsage: folderUsage
        )

        // Inject scanned entries directly
        vm.query = "x"
        vm.query = "/"
        // Populate folderEntries by executing refresh
        vm.coordinator.refresh(force: true)

        let populated = await TestHelpers.eventually(timeout: 2.0) {
            await MainActor.run { vm.folderResults.count == SearchViewModel.folderResultsLimit }
        }
        #expect(populated)
        #expect(vm.folderResults.count == 100)
    }

    @Test func typedQueryReturnsMoreThan8AppResults() async throws {
        let suite = "seek.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        var allIndex: [AppEntry] = []
        for i in 1 ... 20 {
            allIndex.append(AppEntry(
                name: "Productivity App \(i)",
                fileName: "ProductivityApp\(i)",
                url: URL(fileURLWithPath: "/Applications/ProductivityApp\(i).app"),
                bundleID: "com.test.prod\(i)"
            ))
        }
        let capturedIndex = allIndex

        let vm = SearchViewModel(
            usage: UsageStore(defaults: defaults),
            runningProvider: { [] },
            scanner: { capturedIndex },
            launcher: { _, completion in completion(nil) }
        )

        vm.refreshIndex(force: true)
        let loaded = await TestHelpers.eventually(timeout: 2.0) {
            await MainActor.run { !vm.catalog.entries.isEmpty }
        }
        #expect(loaded)

        vm.query = "productivity"
        let ranked = await TestHelpers.eventually(timeout: 2.0) {
            await MainActor.run { vm.results.count == 20 }
        }
        #expect(ranked)
        #expect(vm.results.count > 8)
    }

    @Test func typedQueryReturnsMoreThan8FolderResults() async throws {
        let suite = "seek.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        var allEntries: [FolderEntry] = []
        for i in 1 ... 15 {
            allEntries.append(FolderEntry(
                name: "workspace_project_\(i)",
                url: URL(fileURLWithPath: "/Users/testuser/workspace_project_\(i)")
            ))
        }
        let capturedEntries = allEntries

        let vm = SearchViewModel(
            usage: UsageStore(defaults: defaults),
            runningProvider: { [] },
            scanner: { [] },
            launcher: { _, completion in completion(nil) },
            folderScanner: { _ in FolderScanResult(entries: capturedEntries, truncated: false, unreadableRoots: []) },
            folderRootsProvider: { [] },
            home: "/Users/testuser"
        )

        vm.query = "/workspace"
        let loaded = await TestHelpers.eventually(timeout: 2.0) {
            await MainActor.run { !vm.folderResults.isEmpty }
        }
        #expect(loaded)

        #expect(vm.folderResults.count == 15)
        #expect(vm.folderResults.count > 8)
    }
}
