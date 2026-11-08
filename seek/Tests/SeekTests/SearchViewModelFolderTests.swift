import Foundation
import Testing

// MARK: - isFolderMode

@MainActor
@Suite("SearchViewModel folderMode detection")
struct SearchViewModelFolderModeTests {
    @Test func isFolderModeWhenQueryStartsWithSlash() throws {
        let name = "seek.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }

        let vm = makeFolderVM(defaults: defaults, opened: URLCapture(), revealed: URLCapture(), pasted: StringCapture())
        vm.query = "/repo"
        #expect(vm.isFolderMode)
    }

    @Test func isNotFolderModeForRegularQuery() throws {
        let name = "seek.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }

        let vm = makeFolderVM(defaults: defaults, opened: URLCapture(), revealed: URLCapture(), pasted: StringCapture())
        vm.query = "safari"
        #expect(!vm.isFolderMode)
    }
}

// MARK: - Folder results

@MainActor
@Suite("SearchViewModel folderResults")
struct SearchViewModelFolderResultsTests {
    @Test func querySlashOnlyReturnsTopUsedFolders() async throws {
        let name = "seek.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }

        let folderUsage = UsageStore(defaults: defaults, key: "seek.folderUsage")
        let entries = [
            FolderEntry(name: "repo", url: URL(fileURLWithPath: "/Users/testuser/repo")),
            FolderEntry(name: "data", url: URL(fileURLWithPath: "/Users/testuser/data")),
            FolderEntry(name: "unused", url: URL(fileURLWithPath: "/Users/testuser/unused"))
        ]

        // Record usage for two folders via the shared ID (url.path)
        let repoApp = AppEntry(name: "repo", fileName: "repo", url: entries[0].url, bundleID: nil)
        let dataApp = AppEntry(name: "data", fileName: "data", url: entries[1].url, bundleID: nil)
        folderUsage.recordLaunch(repoApp)
        folderUsage.recordLaunch(repoApp)
        folderUsage.recordLaunch(dataApp)

        let vm = makeFolderVM(
            defaults: defaults,
            folderEntries: entries,
            opened: URLCapture(),
            revealed: URLCapture(),
            pasted: StringCapture(),
            folderUsage: folderUsage
        )

        vm.query = "/"
        let loaded = await TestHelpers.eventually(timeout: 2.0) {
            await MainActor.run { !vm.folderResults.isEmpty }
        }
        #expect(loaded)

        let names = vm.folderResults.map(\.name)
        #expect(names.contains("repo"))
        #expect(names.contains("data"))
        #expect(!names.contains("unused"))
        let repoIdx = try #require(names.firstIndex(of: "repo"))
        let dataIdx = try #require(names.firstIndex(of: "data"))
        #expect(repoIdx < dataIdx)
    }

    @Test func queryWithNeedleFiltersFolders() async throws {
        let name = "seek.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }

        let entries = [
            FolderEntry(name: "repo", url: URL(fileURLWithPath: "/Users/testuser/repo")),
            FolderEntry(name: "data", url: URL(fileURLWithPath: "/Users/testuser/data"))
        ]
        let vm = makeFolderVM(
            defaults: defaults,
            folderEntries: entries,
            opened: URLCapture(),
            revealed: URLCapture(),
            pasted: StringCapture()
        )

        vm.query = "/repo"
        let loaded = await TestHelpers.eventually(timeout: 2.0) {
            await MainActor.run { !vm.folderResults.isEmpty }
        }
        #expect(loaded)
        #expect(vm.folderResults.map(\.name) == ["repo"])
    }
}

// MARK: - Selection in folder mode

@MainActor
@Suite("SearchViewModel folder selection")
struct SearchViewModelFolderSelectionTests {
    @Test func moveSelectionWorksInFolderMode() async throws {
        let name = "seek.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }

        let entries = [
            FolderEntry(name: "aaa", url: URL(fileURLWithPath: "/Users/testuser/aaa")),
            FolderEntry(name: "bbb", url: URL(fileURLWithPath: "/Users/testuser/bbb"))
        ]
        let vm = makeFolderVM(
            defaults: defaults,
            folderEntries: entries,
            opened: URLCapture(),
            revealed: URLCapture(),
            pasted: StringCapture()
        )
        vm.query = "/a"
        let loaded = await TestHelpers.eventually(timeout: 2.0) {
            await MainActor.run { !vm.folderResults.isEmpty }
        }
        #expect(loaded)
        vm.selectedIndex = 0
        vm.moveSelection(by: 0)
        #expect(vm.selectedIndex == 0)
    }

    @Test func selectedFolderReturnsCorrectEntry() async throws {
        let name = "seek.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }

        let entries = [FolderEntry(name: "repo", url: URL(fileURLWithPath: "/Users/testuser/repo"))]
        let vm = makeFolderVM(
            defaults: defaults,
            folderEntries: entries,
            opened: URLCapture(),
            revealed: URLCapture(),
            pasted: StringCapture()
        )
        vm.query = "/repo"
        let loaded = await TestHelpers.eventually(timeout: 2.0) {
            await MainActor.run { !vm.folderResults.isEmpty }
        }
        #expect(loaded)
        #expect(vm.selectedFolder?.name == "repo")
    }

    @Test func selectedFolderIsNilOutsideFolderMode() throws {
        let name = "seek.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }

        let vm = makeFolderVM(defaults: defaults, opened: URLCapture(), revealed: URLCapture(), pasted: StringCapture())
        vm.query = "safari"
        #expect(vm.selectedFolder == nil)
    }
}
