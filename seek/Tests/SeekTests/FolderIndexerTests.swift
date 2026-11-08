import Foundation
import Testing

// MARK: - Helpers

private func makeDir(_ fm: FileManager, at url: URL) throws {
    try fm.createDirectory(at: url, withIntermediateDirectories: true)
}

/// Resolve symlinks for path comparison (macOS: /tmp → /private/tmp).
private func rp(_ url: URL) -> String {
    url.resolvingSymlinksInPath().path
}

// MARK: - FolderIndexer Tests

@Suite("FolderIndexer")
struct FolderIndexerTests {
    // MARK: Basic scanning

    @Test func scansRootAndChildren() throws {
        let fm = FileManager.default
        let tmp = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("FolderIndexerTests-\(UUID().uuidString)")
        try makeDir(fm, at: tmp)
        defer { try? fm.removeItem(at: tmp) }

        let child = tmp.appendingPathComponent("child")
        try makeDir(fm, at: child)

        let result = FolderIndexer.scan(roots: [tmp], fileManager: fm)
        let paths = result.entries.map { rp($0.url) }
        #expect(paths.contains(rp(tmp)))
        #expect(paths.contains(rp(child)))
        #expect(!result.truncated)
        #expect(result.unreadableRoots.isEmpty)
    }

    @Test func rootIsListedEvenWhenEmpty() throws {
        let fm = FileManager.default
        let tmp = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("FolderIndexerTests-\(UUID().uuidString)")
        try makeDir(fm, at: tmp)
        defer { try? fm.removeItem(at: tmp) }

        let result = FolderIndexer.scan(roots: [tmp], fileManager: fm)
        #expect(result.entries.map { rp($0.url) }.contains(rp(tmp)))
    }

    @Test func skipsHiddenFolders() throws {
        let fm = FileManager.default
        let tmp = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("FolderIndexerTests-\(UUID().uuidString)")
        try makeDir(fm, at: tmp)
        defer { try? fm.removeItem(at: tmp) }

        let hidden = tmp.appendingPathComponent(".hidden")
        try makeDir(fm, at: hidden)
        let visible = tmp.appendingPathComponent("visible")
        try makeDir(fm, at: visible)

        let result = FolderIndexer.scan(roots: [tmp], fileManager: fm)
        let paths = result.entries.map { rp($0.url) }
        #expect(!paths.contains(rp(hidden)))
        #expect(paths.contains(rp(visible)))
    }

    @Test func skipsPackageDirectories() throws {
        let fm = FileManager.default
        let tmp = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("FolderIndexerTests-\(UUID().uuidString)")
        try makeDir(fm, at: tmp)
        defer { try? fm.removeItem(at: tmp) }

        // .app bundles are packages; create one and check it is NOT listed
        let appBundle = tmp.appendingPathComponent("MyApp.app")
        try makeDir(fm, at: appBundle)
        let normal = tmp.appendingPathComponent("MyFolder")
        try makeDir(fm, at: normal)

        let result = FolderIndexer.scan(roots: [tmp], fileManager: fm)
        let paths = result.entries.map { rp($0.url) }
        #expect(!paths.contains(rp(appBundle)))
        #expect(paths.contains(rp(normal)))
    }

    @Test func skipsExcludedNames() throws {
        let fm = FileManager.default
        let tmp = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("FolderIndexerTests-\(UUID().uuidString)")
        try makeDir(fm, at: tmp)
        defer { try? fm.removeItem(at: tmp) }

        let nodeModules = tmp.appendingPathComponent("node_modules")
        try makeDir(fm, at: nodeModules)
        let normal = tmp.appendingPathComponent("src")
        try makeDir(fm, at: normal)

        let result = FolderIndexer.scan(roots: [tmp], fileManager: fm)
        let paths = result.entries.map { rp($0.url) }
        #expect(!paths.contains(rp(nodeModules)))
        #expect(paths.contains(rp(normal)))
    }

    @Test func respectsDepthLimit() throws {
        let fm = FileManager.default
        let tmp = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("FolderIndexerTests-\(UUID().uuidString)")
        // Create depth-3 nesting: tmp/a/b/c
        let levelA = tmp.appendingPathComponent("a")
        let levelB = levelA.appendingPathComponent("b")
        let levelC = levelB.appendingPathComponent("c")
        try makeDir(fm, at: levelC)
        defer { try? fm.removeItem(at: tmp) }

        // With maxDepth=2: root (depth 1) + direct children (depth 2) → levelA listed, levelB not
        let result = FolderIndexer.scan(roots: [tmp], maxDepth: 2, fileManager: fm)
        let paths = result.entries.map { rp($0.url) }
        #expect(paths.contains(rp(tmp)))
        #expect(paths.contains(rp(levelA)))
        #expect(!paths.contains(rp(levelB)))
        #expect(!paths.contains(rp(levelC)))
    }

    @Test func truncatesAtMaxEntries() throws {
        let fm = FileManager.default
        let tmp = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("FolderIndexerTests-\(UUID().uuidString)")
        try makeDir(fm, at: tmp)
        defer { try? fm.removeItem(at: tmp) }

        for i in 0 ..< 5 {
            try makeDir(fm, at: tmp.appendingPathComponent("folder\(i)"))
        }

        // Set maxEntries to 3 (including root)
        let result = FolderIndexer.scan(roots: [tmp], maxEntries: 3, fileManager: fm)
        #expect(result.entries.count == 3)
        #expect(result.truncated)
    }

    @Test func deduplicatesOverlappingRoots() throws {
        let fm = FileManager.default
        let tmp = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("FolderIndexerTests-\(UUID().uuidString)")
        try makeDir(fm, at: tmp)
        defer { try? fm.removeItem(at: tmp) }

        let child = tmp.appendingPathComponent("child")
        try makeDir(fm, at: child)

        // Pass both root and child as roots — child should appear only once
        let result = FolderIndexer.scan(roots: [tmp, child], fileManager: fm)
        let resolvedChildPath = rp(child)
        let childPaths = result.entries.map { rp($0.url) }.filter { $0 == resolvedChildPath }
        #expect(childPaths.count == 1)
    }

    @Test func missingRootIsSkippedSilently() {
        let missing = URL(fileURLWithPath: "/tmp/doesNotExist-\(UUID().uuidString)")
        let result = FolderIndexer.scan(roots: [missing])
        #expect(result.entries.isEmpty)
        #expect(result.unreadableRoots.isEmpty)
        #expect(!result.truncated)
    }

    @Test func unreadableRootIsReported() throws {
        let fm = FileManager.default
        let tmp = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("FolderIndexerTests-\(UUID().uuidString)")
        try makeDir(fm, at: tmp)
        defer {
            // Restore permissions so cleanup can remove it
            try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tmp.path)
            try? fm.removeItem(at: tmp)
        }

        // Make tmp unreadable
        try fm.setAttributes([.posixPermissions: 0o000], ofItemAtPath: tmp.path)
        let result = FolderIndexer.scan(roots: [tmp], fileManager: fm)
        let reportedPaths = result.unreadableRoots.map { rp($0) }
        #expect(reportedPaths.contains(rp(tmp)))
    }

    @Test func detectsSymlinkLoop() throws {
        let fm = FileManager.default
        let tmp = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("FolderIndexerTests-\(UUID().uuidString)")
        try makeDir(fm, at: tmp)
        defer { try? fm.removeItem(at: tmp) }

        let real = tmp.appendingPathComponent("real")
        try makeDir(fm, at: real)
        let link = real.appendingPathComponent("loop")
        try fm.createSymbolicLink(at: link, withDestinationURL: tmp)

        // Should complete without infinite loop
        let result = FolderIndexer.scan(roots: [tmp], maxDepth: 8, fileManager: fm)
        // The symlink points back to tmp which is already seen, so it should not appear twice
        let tmpPaths = result.entries.map { rp($0.url) }.filter { $0 == rp(tmp) }
        #expect(tmpPaths.count == 1)
        #expect(!result.truncated)
    }

    @Test func sortedByNameThenPath() throws {
        let fm = FileManager.default
        let tmp = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("FolderIndexerTests-\(UUID().uuidString)")
        try makeDir(fm, at: tmp)
        defer { try? fm.removeItem(at: tmp) }

        for name in ["Zebra", "apple", "mango"] {
            try makeDir(fm, at: tmp.appendingPathComponent(name))
        }

        let result = FolderIndexer.scan(roots: [tmp], fileManager: fm)
        let names = result.entries.map(\.name).filter { ["Zebra", "apple", "mango"].contains($0) }
        #expect(names == ["apple", "mango", "Zebra"])
    }
}
