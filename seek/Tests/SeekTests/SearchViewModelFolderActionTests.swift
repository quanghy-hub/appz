import Foundation
import Testing

// MARK: - Actions in folder mode

@MainActor
@Suite("SearchViewModel folder actions")
struct SearchViewModelFolderActionTests {
    @Test func openSelectedFolderCallsOpenerAndRecordsUsage() async throws {
        let name = "seek.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }

        let entries = [FolderEntry(name: "repo", url: URL(fileURLWithPath: "/Users/testuser/repo"))]
        let opened = URLCapture()
        var launchedCount = 0
        let vm = makeFolderVM(
            defaults: defaults,
            folderEntries: entries,
            opened: opened,
            revealed: URLCapture(),
            pasted: StringCapture()
        )
        vm.onLaunched = { launchedCount += 1 }

        vm.query = "/repo"
        let loaded = await TestHelpers.eventually(timeout: 2.0) {
            await MainActor.run { !vm.folderResults.isEmpty }
        }
        #expect(loaded)

        vm.openSelectedFolder()
        #expect(opened.values.map(\.path) == ["/Users/testuser/repo"])
        #expect(launchedCount == 1)
    }

    @Test func revealSelectedFolderCallsRevealer() async throws {
        let name = "seek.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }

        let entries = [FolderEntry(name: "repo", url: URL(fileURLWithPath: "/Users/testuser/repo"))]
        let revealed = URLCapture()
        var launchedCount = 0
        let vm = makeFolderVM(
            defaults: defaults,
            folderEntries: entries,
            opened: URLCapture(),
            revealed: revealed,
            pasted: StringCapture()
        )
        vm.onLaunched = { launchedCount += 1 }

        vm.query = "/repo"
        let loaded = await TestHelpers.eventually(timeout: 2.0) {
            await MainActor.run { !vm.folderResults.isEmpty }
        }
        #expect(loaded)

        vm.revealSelectedFolder()
        #expect(revealed.values.map(\.path) == ["/Users/testuser/repo"])
        #expect(launchedCount == 1)
    }

    @Test func copySelectedPathWritesToPasteboardAndSetsCopiedFolderID() async throws {
        let name = "seek.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }

        let entries = [FolderEntry(name: "repo", url: URL(fileURLWithPath: "/Users/testuser/repo"))]
        let pasted = StringCapture()
        var launchedCount = 0
        let vm = makeFolderVM(
            defaults: defaults,
            folderEntries: entries,
            opened: URLCapture(),
            revealed: URLCapture(),
            pasted: pasted
        )
        vm.onLaunched = { launchedCount += 1 }

        vm.query = "/repo"
        let loaded = await TestHelpers.eventually(timeout: 2.0) {
            await MainActor.run { !vm.folderResults.isEmpty }
        }
        #expect(loaded)

        vm.copySelectedPath(quoted: false)
        #expect(pasted.values == ["/Users/testuser/repo"])
        #expect(vm.copiedFolderID == "/Users/testuser/repo")
        #expect(launchedCount == 0, "onLaunched must NOT be called: panel stays open")
    }

    @Test func copySelectedPathWithQuotingQuotesPath() async throws {
        let name = "seek.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }

        let entries = [FolderEntry(name: "my repo", url: URL(fileURLWithPath: "/Users/testuser/my repo"))]
        let pasted = StringCapture()
        let vm = makeFolderVM(
            defaults: defaults,
            folderEntries: entries,
            opened: URLCapture(),
            revealed: URLCapture(),
            pasted: pasted
        )

        vm.query = "/my repo"
        let loaded = await TestHelpers.eventually(timeout: 2.0) {
            await MainActor.run { !vm.folderResults.isEmpty }
        }
        #expect(loaded)

        vm.copySelectedPath(quoted: true)
        #expect(pasted.values == ["'/Users/testuser/my repo'"])
        #expect(vm.copiedFolderID == "/Users/testuser/my repo")
    }

    @Test func copiedFolderIDClearedOnQueryChange() async throws {
        let name = "seek.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }

        let entries = [FolderEntry(name: "repo", url: URL(fileURLWithPath: "/Users/testuser/repo"))]
        let pasted = StringCapture()
        let vm = makeFolderVM(
            defaults: defaults,
            folderEntries: entries,
            opened: URLCapture(),
            revealed: URLCapture(),
            pasted: pasted
        )

        vm.query = "/repo"
        let loaded = await TestHelpers.eventually(timeout: 2.0) {
            await MainActor.run { !vm.folderResults.isEmpty }
        }
        #expect(loaded)

        vm.copySelectedPath(quoted: false)
        #expect(vm.copiedFolderID != nil)
        vm.query = "/repox"
        #expect(vm.copiedFolderID == nil)
    }

    @Test func copiedFolderIDClearedOnReset() async throws {
        let name = "seek.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }

        let entries = [FolderEntry(name: "repo", url: URL(fileURLWithPath: "/Users/testuser/repo"))]
        let pasted = StringCapture()
        let vm = makeFolderVM(
            defaults: defaults,
            folderEntries: entries,
            opened: URLCapture(),
            revealed: URLCapture(),
            pasted: pasted
        )

        vm.query = "/repo"
        let loaded = await TestHelpers.eventually(timeout: 2.0) {
            await MainActor.run { !vm.folderResults.isEmpty }
        }
        #expect(loaded)

        vm.copySelectedPath(quoted: false)
        #expect(vm.copiedFolderID != nil)
        vm.reset()
        #expect(vm.copiedFolderID == nil)
    }

    @Test func launchSelectedDispatchesToOpenFolderInFolderMode() async throws {
        let name = "seek.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }

        let entries = [FolderEntry(name: "repo", url: URL(fileURLWithPath: "/Users/testuser/repo"))]
        let opened = URLCapture()
        let vm = makeFolderVM(
            defaults: defaults,
            folderEntries: entries,
            opened: opened,
            revealed: URLCapture(),
            pasted: StringCapture()
        )

        vm.query = "/repo"
        let loaded = await TestHelpers.eventually(timeout: 2.0) {
            await MainActor.run { !vm.folderResults.isEmpty }
        }
        #expect(loaded)

        vm.launchSelected()
        #expect(!opened.values.isEmpty)
    }
}
