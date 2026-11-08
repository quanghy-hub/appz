import Foundation
import Testing

// MARK: - Ghost bundle helpers

private func makeGhostFixture() throws -> URL {
    // Creates:
    //   root/
    //     Real.app/Contents/MacOS/Real        <- has executable -> listed
    //     Ghost.app/Contents/MacOS/           <- has Info.plist (bundleID) but NO executable -> skipped
    //     Bare.app/                           <- no Info.plist -> listed (bare dir)
    //     Wrapper/
    //       CapCutLike.app/Info.plist         <- iOS wrapper layout, no executable -> skipped
    //       WrappedBundle                     <- marker file
    let fm = FileManager.default
    let root = fm.temporaryDirectory
        .appendingPathComponent("seek-ghost-\(UUID().uuidString)", isDirectory: true)

    // Real.app — full Contents/MacOS/<executable>
    let realMacOS = root.appendingPathComponent("Real.app/Contents/MacOS", isDirectory: true)
    try fm.createDirectory(at: realMacOS, withIntermediateDirectories: true)
    let realExec = realMacOS.appendingPathComponent("Real")
    try Data([0x7F, 0x45, 0x4C, 0x46]).write(to: realExec) // dummy bytes
    let realPlist: [String: Any] = [
        "CFBundleIdentifier": "com.test.real",
        "CFBundleExecutable": "Real"
    ]
    let realPlistData = try PropertyListSerialization.data(fromPropertyList: realPlist, format: .xml, options: 0)
    try realPlistData.write(to: root.appendingPathComponent("Real.app/Contents/Info.plist"))

    // Ghost.app — has Info.plist (bundleID) but NO executable file
    let ghostContents = root.appendingPathComponent("Ghost.app/Contents", isDirectory: true)
    try fm.createDirectory(at: ghostContents, withIntermediateDirectories: true)
    let ghostPlist: [String: Any] = [
        "CFBundleIdentifier": "com.test.ghost",
        "CFBundleExecutable": "Ghost"
    ]
    // Note: Contents/MacOS/Ghost is NOT created
    let ghostPlistData = try PropertyListSerialization.data(fromPropertyList: ghostPlist, format: .xml, options: 0)
    try ghostPlistData.write(to: ghostContents.appendingPathComponent("Info.plist"))

    // Bare.app — no Info.plist at all, bare directory
    try fm.createDirectory(
        at: root.appendingPathComponent("Bare.app", isDirectory: true),
        withIntermediateDirectories: true
    )

    // iOS-wrapper layout: a Wrapper/ subdir containing CapCutLike.app with Info.plist but no executable
    let wrapperApp = root.appendingPathComponent("Wrapper/CapCutLike.app", isDirectory: true)
    try fm.createDirectory(at: wrapperApp, withIntermediateDirectories: true)
    let wrapperPlist: [String: Any] = [
        "CFBundleIdentifier": "com.test.wrapper",
        "CFBundleExecutable": "CapCutLike"
    ]
    let wrapperPlistData = try PropertyListSerialization.data(fromPropertyList: wrapperPlist, format: .xml, options: 0)
    try wrapperPlistData.write(to: wrapperApp.appendingPathComponent("Info.plist"))
    // WrappedBundle marker
    try Data().write(to: root.appendingPathComponent("Wrapper/WrappedBundle"))

    return root
}

@Suite("AppScanner Ghost Bundle Tests")
struct AppScannerGhostBundleTests {
    @Test func bundleWithExecutableIsListed() throws {
        let root = try makeGhostFixture()
        defer { try? FileManager.default.removeItem(at: root) }

        let entries = AppScanner.scan(roots: [root])
        let names = Set(entries.map(\.name))
        #expect(names.contains("Real"), "Real.app has an executable and must be listed")
    }

    @Test func bundleWithoutExecutableIsSkipped() throws {
        let root = try makeGhostFixture()
        defer { try? FileManager.default.removeItem(at: root) }

        let entries = AppScanner.scan(roots: [root])
        let names = Set(entries.map(\.name))
        #expect(!names.contains("Ghost"), "Ghost.app has a bundleID but no executable — must be skipped")
    }

    @Test func bareDirWithNoInfoPlistIsListed() throws {
        let root = try makeGhostFixture()
        defer { try? FileManager.default.removeItem(at: root) }

        let entries = AppScanner.scan(roots: [root])
        let names = Set(entries.map(\.name))
        #expect(names.contains("Bare"), "Bare.app has no Info.plist (no bundleID) — must still be listed")
    }

    @Test func iOSWrapperLayoutIsSkipped() throws {
        let root = try makeGhostFixture()
        defer { try? FileManager.default.removeItem(at: root) }

        let entries = AppScanner.scan(roots: [root])
        let names = Set(entries.map(\.name))
        #expect(!names.contains("CapCutLike"), "iOS wrapper app without executable must be skipped")
    }
}

@Suite("AppScanner Tests")
struct AppScannerTests {
    private func makeFixture() throws -> URL {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("seek-scan-\(UUID().uuidString)", isDirectory: true)
        let dirs = ["A.app", "Sub/B.app", "C.app/Contents/D.app", "X/Y/E.app", "X/Y/Z/F.app", "A.app/Contents"]
        for dir in dirs {
            try fm.createDirectory(at: root.appendingPathComponent(dir, isDirectory: true), withIntermediateDirectories: true)
        }

        // A.app has a full bundle: Info.plist with bundleID + executable file → must be listed.
        let aContents = root.appendingPathComponent("A.app/Contents", isDirectory: true)
        let aMacOS = aContents.appendingPathComponent("MacOS", isDirectory: true)
        try fm.createDirectory(at: aMacOS, withIntermediateDirectories: true)
        try Data([0x00]).write(to: aMacOS.appendingPathComponent("A")) // dummy executable file
        let plist: [String: Any] = ["CFBundleIdentifier": "test.a", "CFBundleName": "A", "CFBundleExecutable": "A"]
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try data.write(to: aContents.appendingPathComponent("Info.plist"))
        return root
    }

    @Test
    func findsAppsWithinDepthAndSkipsNestedBundles() throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }

        let entries = AppScanner.scan(roots: [root])
        #expect(Set(entries.map(\.name)) == ["A", "B", "C", "E"])

        let a = entries.first { $0.name == "A" }
        #expect(a?.bundleID == "test.a")
    }

    @Test
    func duplicateRootsProduceNoDuplicateEntries() throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }

        let entries = AppScanner.scan(roots: [root, root])
        // Count is derived from makeFixture: A, B, C, E are found within maxDepth=2
        let expectedNames: Set = ["A", "B", "C", "E"]
        #expect(entries.count == expectedNames.count)
        #expect(Set(entries.map(\.id)).count == entries.count)
    }

    @Test
    func unreadableRootDoesNotCrashAndReturnsPartialResult() throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }

        let nonExistent = URL(fileURLWithPath: "/tmp/seek-no-such-dir-\(UUID().uuidString)")
        // nonExistent is first; root is second. We should still get results from root.
        let entries = AppScanner.scan(roots: [nonExistent, root])
        #expect(!entries.isEmpty)
        #expect(Set(entries.map(\.name)) == ["A", "B", "C", "E"])
    }
}
