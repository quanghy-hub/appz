import Foundation
import Testing

@Suite("FdIndexer")
struct FdIndexerTests {
    @Test func argumentsStructure() {
        let roots = [URL(fileURLWithPath: "/tmp/root1"), URL(fileURLWithPath: "/tmp/root2")]
        let excluded: Set = ["node_modules", ".git", "DerivedData"]
        let args = FdIndexer.arguments(roots: roots, maxDepth: 7, maxResults: 100, excludedNames: excluded)

        #expect(args.contains("--no-ignore"))
        #expect(args.contains("--print0"))
        #expect(args.contains("--max-depth"))
        if let idx = args.firstIndex(of: "--max-depth") {
            #expect(idx + 1 < args.count)
            #expect(args[idx + 1] == "7")
        }

        // Both --type values (f and d)
        let typeIndices = args.indices.filter { args[$0] == "--type" }
        let typeValues = typeIndices.compactMap { $0 + 1 < args.count ? args[$0 + 1] : nil }
        #expect(typeValues.contains("f"))
        #expect(typeValues.contains("d"))

        // Excluded names
        for name in excluded {
            #expect(args.contains(name))
        }

        // Package globs
        let expectedGlobs = ["*.app", "*.bundle", "*.framework", "*.xcodeproj", "*.xcworkspace", "*.photoslibrary"]
        for glob in expectedGlobs {
            #expect(args.contains(glob))
        }

        // Ends with ".", a "--" guard, then the root paths in order
        let expectedSuffix = [".", "--"] + roots.map(\.path)
        let actualSuffix = Array(args.suffix(expectedSuffix.count))
        #expect(actualSuffix == expectedSuffix)
    }

    @Test func rootsAreDedupedThroughSymlinks() {
        // /tmp is a symlink to /private/tmp on macOS.
        let resolvedTmp = URL(fileURLWithPath: "/tmp").resolvingSymlinksInPath()
        let roots = [
            URL(fileURLWithPath: "/tmp", isDirectory: true),
            URL(fileURLWithPath: resolvedTmp.path, isDirectory: true),
            URL(fileURLWithPath: "/tmp", isDirectory: true)
        ]
        let normalized = FdIndexer.normalizedRoots(roots)
        #expect(normalized.count == 1, "symlinked duplicates must collapse: \(normalized.map(\.path))")
        #expect(normalized.first?.path == resolvedTmp.path)

        // Distinct roots survive.
        let two = FdIndexer.normalizedRoots([
            URL(fileURLWithPath: "/tmp"),
            URL(fileURLWithPath: "/Users")
        ])
        #expect(two.count == 2)
    }

    /// A root that starts with "-" must reach fd after the `--` separator.
    @Test func dashRootFollowsSeparator() {
        let args = FdIndexer.arguments(
            roots: [URL(fileURLWithPath: "-/weird")],
            maxDepth: 2,
            maxResults: 5,
            excludedNames: []
        )
        let separatorIndex = args.firstIndex(of: "--")
        #expect(separatorIndex != nil)
        if let separatorIndex {
            #expect(args[separatorIndex + 1] == URL(fileURLWithPath: "-/weird").path)
        }
    }

    @Test func parseNULSeparatedSample() throws {
        let fm = FileManager.default
        let root = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("FdIndexerTests-Parse-\(UUID().uuidString)")
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        let dirPath = "\(root.path)/sub/"
        let filePath = "\(root.path)/file.txt"
        let rootPath = "\(root.path)/"

        // NUL-separated sample containing dir, file, duplicate dir, and the root itself
        let sample = "\(dirPath)\0\(filePath)\0\(dirPath)\0\(rootPath)\0"
        guard let data = sample.data(using: .utf8) else {
            Issue.record("Failed to create sample data")
            return
        }

        let result = FdIndexer.parse(data, roots: [root], maxEntries: 10, fileManager: fm)

        // isDirectory set correctly, slash stripped
        let subEntry = result.entries.first { $0.name == "sub" }
        #expect(subEntry != nil)
        #expect(subEntry?.isDirectory == true)
        #expect(subEntry?.url.path == "\(root.path)/sub")

        let fileEntry = result.entries.first { $0.name == "file.txt" }
        #expect(fileEntry != nil)
        #expect(fileEntry?.isDirectory == false)
        #expect(fileEntry?.url.path == "\(root.path)/file.txt")

        // Roots included once
        let rootMatches = result.entries.filter { $0.url.standardized.path == root.standardized.path }
        #expect(rootMatches.count == 1)
        #expect(rootMatches.first?.isDirectory == true)

        // Duplicates removed (sub appears only once)
        let subMatches = result.entries.filter {
            $0.url.standardized.path == URL(fileURLWithPath: "\(root.path)/sub").standardized.path
        }
        #expect(subMatches.count == 1)

        // Total entries: root, sub, file.txt (3 total)
        #expect(result.entries.count == 3)

        // Sorted by (normalizedName, url.path) with plain <
        for i in 0 ..< (result.entries.count - 1) {
            let a = result.entries[i]
            let b = result.entries[i + 1]
            if a.normalizedName == b.normalizedName {
                #expect(a.url.path < b.url.path)
            } else {
                #expect(a.normalizedName < b.normalizedName)
            }
        }

        #expect(!result.truncated)

        // Truncated flag when fd returned at least maxEntries results
        // sample has 4 NUL chunks, so maxEntries: 4 or fewer triggers truncated = true
        let truncatedResult = FdIndexer.parse(data, roots: [root], maxEntries: 4, fileManager: fm)
        #expect(truncatedResult.truncated)
    }

    @Test func executableURLCandidateResolution() throws {
        let fm = FileManager.default
        let tmpDir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("FdIndexerTests-Exec-\(UUID().uuidString)")
        try fm.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tmpDir) }

        let nonExistent = tmpDir.appendingPathComponent("nonexistent-fd")
        let execFile = tmpDir.appendingPathComponent("mock-fd")
        try "#!/bin/sh\nexit 0\n".write(to: execFile, atomically: true, encoding: .utf8)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: execFile.path)

        // Non-existent candidates return nil
        #expect(FdIndexer.executableURL(candidates: [nonExistent], fileManager: fm) == nil)
        #expect(FdIndexer.executableURL(candidates: [], fileManager: fm) == nil)

        // First executable candidate returned
        let found = FdIndexer.executableURL(candidates: [nonExistent, execFile], fileManager: fm)
        #expect(found?.path == execFile.path)
    }

    @Test func scanBehavior() {
        let root = URL(fileURLWithPath: NSTemporaryDirectory())
        let fakeExec = URL(fileURLWithPath: "/bin/echo")

        // Returns nil only when fd itself is unavailable (the caller may then use the DFS).
        let nilExecResult = FdIndexer.scan(roots: [root], executable: nil)
        #expect(nilExecResult == nil)

        // Any other failure is reported instead of silently falling back to the DFS.
        struct MockError: Error {}
        let throwingResult = FdIndexer.scan(
            roots: [root],
            executable: fakeExec,
            run: { _, _, _ in throw MockError() }
        )
        #expect(throwingResult != nil)
        #expect(throwingResult?.failure != nil)
        // Only the (existing) root entry is present: no partial records, but no silent
        // `nil` either, so the caller will not fall back to the slow DFS.
        #expect(throwingResult?.entries.count == 1)

        // A timeout keeps the partial records that were already streamed.
        let partial = FdIndexer.scan(
            roots: [root],
            executable: fakeExec,
            run: { _, _, _ in
                FdRunOutput(records: ["\(root.path)/partial.txt"], truncated: false, failure: .timedOut)
            }
        )
        #expect(partial?.failure == .timedOut)
        #expect(partial?.entries.contains { $0.name == "partial.txt" } == true)

        // Uses injected run's output otherwise
        let sample = ["\(root.path)/item.txt"]
        let successResult = FdIndexer.scan(
            roots: [root],
            executable: fakeExec,
            run: { _, _, _ in FdRunOutput(records: sample) }
        )
        #expect(successResult != nil)
        #expect(successResult?.failure == nil)
        #expect(successResult?.entries.contains { $0.name == "item.txt" } == true)
    }

    @Test func cappedRunMarksResultTruncated() {
        let root = URL(fileURLWithPath: NSTemporaryDirectory())
        let result = FdIndexer.result(
            records: [
                "\(root.path)/a/", "\(root.path)/b/", "\(root.path)/c/"
            ],
            roots: [root],
            maxEntries: 2,
            truncated: false
        )
        #expect(result.truncated)
        #expect(result.entries.count == 2)
    }

    @Test func integrationWithFdBinary() throws {
        let fdPath = "/opt/homebrew/bin/fd"
        guard FileManager.default.isExecutableFile(atPath: fdPath) else {
            return
        }

        let fm = FileManager.default
        let base = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("FdIndexerTests-Integration-\(UUID().uuidString)")
        try fm.createDirectory(at: base, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: base) }

        let a = base.appendingPathComponent("a")
        let b = a.appendingPathComponent("b")
        let nodeModules = a.appendingPathComponent("node_modules")
        let hidden = a.appendingPathComponent(".hidden")

        try fm.createDirectory(at: b, withIntermediateDirectories: true)
        try fm.createDirectory(at: nodeModules, withIntermediateDirectories: true)
        try fm.createDirectory(at: hidden, withIntermediateDirectories: true)

        let fileTxt = b.appendingPathComponent("file.txt")
        let xJs = nodeModules.appendingPathComponent("x.js")
        let yTxt = hidden.appendingPathComponent("y.txt")

        try "file".write(to: fileTxt, atomically: true, encoding: .utf8)
        try "x".write(to: xJs, atomically: true, encoding: .utf8)
        try "y".write(to: yTxt, atomically: true, encoding: .utf8)

        let result = FdIndexer.scan(
            roots: [a],
            executable: URL(fileURLWithPath: fdPath)
        )

        #expect(result != nil)
        guard let entries = result?.entries else { return }

        let names = Set(entries.map(\.name))
        #expect(names.contains("file.txt"))
        #expect(names.contains("b"))
        #expect(!names.contains("node_modules"))
        #expect(!names.contains("x.js"))
        #expect(!names.contains(".hidden"))
        #expect(!names.contains("y.txt"))

        let fileEntry = entries.first { $0.name == "file.txt" }
        #expect(fileEntry?.isDirectory == false)

        let bEntry = entries.first { $0.name == "b" }
        #expect(bEntry?.isDirectory == true)
    }

    @Test func matcherRanksDirectoryBeforeFileOnTie() {
        let dir = FolderEntry(name: "alpha", url: URL(fileURLWithPath: "/tmp/a/alpha"), isDirectory: true)
        let file = FolderEntry(name: "alpha", url: URL(fileURLWithPath: "/tmp/b/alpha"), isDirectory: false)
        let results = FolderMatcher.rank(query: "alpha", entries: [file, dir], usage: [:], home: "/tmp")
        #expect(results.count == 2)
        #expect(results[0].isDirectory == true)
        #expect(results[1].isDirectory == false)
    }
}
