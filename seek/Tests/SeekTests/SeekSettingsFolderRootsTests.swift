import Foundation
import Testing

@MainActor
@Suite("SeekSettings folderRoots")
struct SeekSettingsFolderRootsTests {
    private struct Ctx {
        let name: String
        let defaults: UserDefaults
        let settings: SeekSettings
    }

    private func make() throws -> Ctx {
        let name = "seek.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        return Ctx(name: name, defaults: defaults, settings: SeekSettings(defaults: defaults))
    }

    // MARK: Defaults

    @Test func defaultRootsWhenKeyAbsent() throws {
        let ctx = try make()
        defer { ctx.defaults.removePersistentDomain(forName: ctx.name) }

        let expected = SeekSettings.defaultFolderRoots(home: NSHomeDirectory())
        #expect(ctx.settings.folderRoots == expected)
    }

    @Test func defaultRootsContainFiveEntries() {
        let roots = SeekSettings.defaultFolderRoots(home: "/Users/huy")
        #expect(roots.count == 5)
        #expect(roots.contains("/Users/huy/data"))
        #expect(roots.contains("/Users/huy/repo"))
        #expect(roots.contains("/Users/huy/Desktop"))
        #expect(roots.contains("/Users/huy/Documents"))
        #expect(roots.contains("/Users/huy/Downloads"))
    }

    // MARK: Persistence

    @Test func folderRootsPersistedAndReloaded() throws {
        let ctx = try make()
        defer { ctx.defaults.removePersistentDomain(forName: ctx.name) }

        let fm = FileManager.default
        let tmp = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("FolderRootsTests-\(UUID().uuidString)")
        try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tmp) }

        let result = ctx.settings.addFolderRoot(tmp)
        #expect(result == .added)

        let reloaded = SeekSettings(defaults: ctx.defaults)
        #expect(reloaded.folderRoots.contains(tmp.standardized.path))
    }

    // MARK: Explicit empty list is honoured

    @Test func explicitEmptyListIsHonoured() throws {
        let ctx = try make()
        defer { ctx.defaults.removePersistentDomain(forName: ctx.name) }

        for root in ctx.settings.folderRoots {
            ctx.settings.removeFolderRoot(root)
        }
        #expect(ctx.settings.folderRoots.isEmpty)

        let reloaded = SeekSettings(defaults: ctx.defaults)
        #expect(reloaded.folderRoots.isEmpty, "explicit empty list must stay empty on reload")
    }

    // MARK: addFolderRoot

    @Test func addRootReturnsAdded() throws {
        let ctx = try make()
        defer { ctx.defaults.removePersistentDomain(forName: ctx.name) }

        let fm = FileManager.default
        let tmp = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("FolderRootsTests-\(UUID().uuidString)")
        try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tmp) }

        #expect(ctx.settings.addFolderRoot(tmp) == .added)
        #expect(ctx.settings.folderRoots.contains(tmp.standardized.path))
    }

    @Test func addDuplicateReturnsDuplicate() throws {
        let ctx = try make()
        defer { ctx.defaults.removePersistentDomain(forName: ctx.name) }

        let fm = FileManager.default
        let tmp = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("FolderRootsTests-\(UUID().uuidString)")
        try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tmp) }

        ctx.settings.addFolderRoot(tmp)
        #expect(ctx.settings.addFolderRoot(tmp) == .duplicate)
    }

    @Test func addNonDirectoryReturnsNotADirectory() throws {
        let ctx = try make()
        defer { ctx.defaults.removePersistentDomain(forName: ctx.name) }

        let missing = URL(fileURLWithPath: "/tmp/doesNotExist-\(UUID().uuidString)")
        #expect(ctx.settings.addFolderRoot(missing) == .notADirectory)
    }

    @Test func addSubfolderOfExistingReturnsCovered() throws {
        let ctx = try make()
        defer { ctx.defaults.removePersistentDomain(forName: ctx.name) }

        let fm = FileManager.default
        let parent = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("FolderRootsTests-\(UUID().uuidString)")
        let child = parent.appendingPathComponent("sub")
        try fm.createDirectory(at: child, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: parent) }

        ctx.settings.addFolderRoot(parent)
        let result = ctx.settings.addFolderRoot(child)
        guard case let .coveredByExisting(existing) = result else {
            Issue.record("Expected coveredByExisting, got \(result)")
            return
        }
        #expect(existing == parent.standardized.path)
    }

    @Test func addParentOfExistingReplacesChildren() throws {
        let ctx = try make()
        defer { ctx.defaults.removePersistentDomain(forName: ctx.name) }

        // Start fresh
        for r in ctx.settings.folderRoots {
            ctx.settings.removeFolderRoot(r)
        }

        let fm = FileManager.default
        let parent = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("FolderRootsTests-\(UUID().uuidString)")
        let child = parent.appendingPathComponent("sub")
        try fm.createDirectory(at: child, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: parent) }

        ctx.settings.addFolderRoot(child)
        let result = ctx.settings.addFolderRoot(parent)
        guard case let .replacedChildren(removed) = result else {
            Issue.record("Expected replacedChildren, got \(result)")
            return
        }
        #expect(removed.contains(child.standardized.path))
        #expect(ctx.settings.folderRoots.contains(parent.standardized.path))
        #expect(!ctx.settings.folderRoots.contains(child.standardized.path))
    }

    // MARK: removeFolderRoot

    @Test func removeDropsRoot() throws {
        let ctx = try make()
        defer { ctx.defaults.removePersistentDomain(forName: ctx.name) }

        let fm = FileManager.default
        let tmp = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("FolderRootsTests-\(UUID().uuidString)")
        try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tmp) }

        ctx.settings.addFolderRoot(tmp)
        ctx.settings.removeFolderRoot(tmp.standardized.path)
        #expect(!ctx.settings.folderRoots.contains(tmp.standardized.path))
    }

    // MARK: resetFolderRoots

    @Test func resetRestoresDefaults() throws {
        let ctx = try make()
        defer { ctx.defaults.removePersistentDomain(forName: ctx.name) }

        for r in ctx.settings.folderRoots {
            ctx.settings.removeFolderRoot(r)
        }
        #expect(ctx.settings.folderRoots.isEmpty)

        ctx.settings.resetFolderRoots()
        let expected = SeekSettings.defaultFolderRoots(home: NSHomeDirectory())
        #expect(ctx.settings.folderRoots == expected)
    }
}

// MARK: - UsageStore dual-key tests

@MainActor
@Suite("UsageStore dual key")
struct UsageStoreDualKeyTests {
    @Test func twoKeysDoNotInterfere() throws {
        let name = "seek.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }

        let appStore = UsageStore(defaults: defaults, key: "seek.usage")
        let folderStore = UsageStore(defaults: defaults, key: "seek.folderUsage")

        let appEntry = AppEntry(
            name: "Safari", fileName: "Safari",
            url: URL(fileURLWithPath: "/Applications/Safari.app"),
            bundleID: "com.apple.Safari"
        )
        let folderEntry = AppEntry(
            name: "repo", fileName: "repo",
            url: URL(fileURLWithPath: "/Users/huy/repo"),
            bundleID: nil
        )

        appStore.recordLaunch(appEntry)
        appStore.recordLaunch(appEntry)
        folderStore.recordLaunch(folderEntry)

        #expect(appStore.counts[appEntry.id] == 2)
        #expect(folderStore.counts[folderEntry.id] == 1)
        #expect(folderStore.counts[appEntry.id] == nil)
        #expect(appStore.counts[folderEntry.id] == nil)
    }

    @Test func pruneOnOneKeyDoesNotAffectOther() throws {
        let name = "seek.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }

        let appStore = UsageStore(defaults: defaults, key: "seek.usage")
        let folderStore = UsageStore(defaults: defaults, key: "seek.folderUsage")

        let appEntry = AppEntry(
            name: "Safari", fileName: "Safari",
            url: URL(fileURLWithPath: "/Applications/Safari.app"),
            bundleID: "com.apple.Safari"
        )
        let folderEntry = AppEntry(
            name: "repo", fileName: "repo",
            url: URL(fileURLWithPath: "/Users/huy/repo"),
            bundleID: nil
        )

        appStore.recordLaunch(appEntry)
        folderStore.recordLaunch(folderEntry)

        appStore.prune(keeping: [])
        #expect(appStore.counts.isEmpty)
        #expect(folderStore.counts[folderEntry.id] == 1)
    }
}
