import Foundation
import Testing

// MARK: - H2a: Scan Storm regression

@MainActor
@Suite("SearchViewModel H2a: scan storm prevention")
struct SearchViewModelScanStormTests {
    /// Typing "/r", "/re", "/rep", "/repo" must NOT trigger more than one scan when
    /// the first scan has not finished yet (folderEntries.isEmpty && lastFolderScanDate == nil).
    @Test func noScanStormOnRapidTyping() async throws {
        let name = "seek.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }

        let counter = ScanCounter()
        // Scanner that takes some time so it is still in-flight during rapid typing
        let (gate, gateContinuation) = AsyncStream<Void>.makeStream()
        let vm = SearchViewModel(
            usage: UsageStore(defaults: defaults),
            runningProvider: { [] },
            scanner: { [] },
            launcher: { _, c in c(nil) },
            folderScanner: { _ in
                await counter.inc()
                for await _ in gate {
                    break
                }
                return FolderScanResult(entries: [], truncated: false, unreadableRoots: [])
            },
            folderRootsProvider: { [] },
            folderOpener: { @MainActor _ in },
            folderRevealer: { @MainActor _ in },
            pathPasteboardWriter: { @MainActor _ in },
            home: "/Users/testuser"
        )

        // Simulate typing "/r" → "/re" → "/rep" → "/repo" before first scan finishes
        vm.query = "/r"
        vm.query = "/re"
        vm.query = "/rep"
        vm.query = "/repo"

        // Wait for the first (and only) scan to start
        let started = await TestHelpers.eventually(timeout: 2.0) { await counter.value >= 1 }
        #expect(started, "at least one scan should start")

        // Allow scan to complete
        gateContinuation.yield()
        gateContinuation.finish()

        // After 4 keystrokes with no completed scan, there must be at most 1 scan launched
        let scanCount = await counter.value
        #expect(scanCount == 1, "scan storm: expected 1 scan, got \(scanCount)")
    }

    /// A non-forced refresh returns false when a scan is in-flight (isFolderIndexing == true).
    @Test func nonForcedRefreshReturnsFalseWhileIndexing() async throws {
        let name = "seek.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }

        let (gate, gateContinuation) = AsyncStream<Void>.makeStream()
        let vm = SearchViewModel(
            usage: UsageStore(defaults: defaults),
            runningProvider: { [] },
            scanner: { [] },
            launcher: { _, c in c(nil) },
            folderScanner: { _ in
                for await _ in gate {
                    break
                }
                return FolderScanResult(entries: [], truncated: false, unreadableRoots: [])
            },
            folderRootsProvider: { [] },
            folderOpener: { @MainActor _ in },
            folderRevealer: { @MainActor _ in },
            pathPasteboardWriter: { @MainActor _ in },
            home: "/Users/testuser"
        )

        // Start a forced scan (simulating foldersRootsChanged or first entry)
        vm.refreshFolderIndex(force: true)

        // While it is in flight, isFolderIndexing should be true
        let indexing = await TestHelpers.eventually(timeout: 2.0) {
            await MainActor.run { vm.isFolderIndexing }
        }
        #expect(indexing, "isFolderIndexing should be true while scan is in flight")

        // A non-forced refresh must return false while indexing
        let result = vm.refreshFolderIndex(force: false)
        #expect(result == false, "non-forced refresh must return false while indexing")

        // Release the gate so the scan finishes
        gateContinuation.yield()
        gateContinuation.finish()

        // isFolderIndexing should become false after completion
        let done = await TestHelpers.eventually(timeout: 2.0) {
            await MainActor.run { !vm.isFolderIndexing }
        }
        #expect(done, "isFolderIndexing should be false after scan completes")
    }

    /// Verifies isFolderIndexing is published and starts false
    @Test func isFolderIndexingStartsFalse() throws {
        let name = "seek.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }

        let vm = makeFolderVM(
            defaults: defaults,
            opened: URLCapture(),
            revealed: URLCapture(),
            pasted: StringCapture()
        )
        #expect(!vm.isFolderIndexing)
    }
}

// MARK: - H2a: folderRefreshInterval separate from minRefreshInterval

@MainActor
@Suite("SearchViewModel H2a: folderRefreshInterval")
struct VMFolderRefreshIntervalTests {
    /// The folder cooldown is controlled by its own parameter, not minRefreshInterval.
    @Test func folderRefreshIntervalIsSeparateFromAppInterval() async throws {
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
            folderScanner: { _ in FolderScanResult(entries: [], truncated: false, unreadableRoots: []) },
            folderRootsProvider: { [] },
            folderOpener: { @MainActor _ in },
            folderRevealer: { @MainActor _ in },
            pathPasteboardWriter: { @MainActor _ in },
            home: "/Users/testuser",
            folderRefreshInterval: 60
        )

        // First scan
        vm.refreshFolderIndex(force: true)
        let done = await TestHelpers.eventually(timeout: 2.0) {
            await MainActor.run { vm.lastFolderScanDateForTest != nil }
        }
        #expect(done)

        // Advance 11 s — past app cooldown (10s) but not folder cooldown (60s)
        fakeNow = fakeNow.addingTimeInterval(11)
        // Non-forced folder refresh should still be blocked by 60s interval
        #expect(vm.refreshFolderIndex(force: false) == false, "folder cooldown is 60s, 11s is not enough")

        // App refresh at 11s should be allowed (10s interval)
        #expect(vm.refreshIndex(force: false) == true, "app interval is 10s, 11s is enough")

        // Advance another 50 s to exceed the 60s folder cooldown
        fakeNow = fakeNow.addingTimeInterval(50)
        #expect(vm.refreshFolderIndex(force: false) == true, "61s has elapsed, folder refresh allowed")
    }
}

// MARK: - H2a: moveSelection clears copiedPath

@MainActor
@Suite("SearchViewModel H2a: moveSelection clears copiedPath")
struct VMMoveSelectionClearsCopiedTests {
    @Test func moveSelectionClearsCopiedPath() async throws {
        let name = "seek.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }

        let entries = [
            FolderEntry(name: "aaa", url: URL(fileURLWithPath: "/Users/testuser/aaa")),
            FolderEntry(name: "bbb", url: URL(fileURLWithPath: "/Users/testuser/bbb"))
        ]
        let pasted = StringCapture()
        let vm = makeFolderVM(
            defaults: defaults,
            folderEntries: entries,
            opened: URLCapture(),
            revealed: URLCapture(),
            pasted: pasted
        )

        // Query "/a" returns ["aaa"] via FolderMatcher (needle = "a")
        vm.query = "/a"
        let loaded = await TestHelpers.eventually(timeout: 2.0) {
            await MainActor.run { !vm.folderResults.isEmpty }
        }
        #expect(loaded)

        vm.selectedIndex = 0
        vm.copySelectedPath(quoted: false)
        #expect(vm.copiedPath != nil, "copiedPath should be set after copy")

        // moveSelection clears copiedPath even when delta=0 and results has only 1 entry
        vm.moveSelection(by: 0)
        #expect(vm.copiedPath == nil, "moveSelection must clear copiedPath")
    }
}
