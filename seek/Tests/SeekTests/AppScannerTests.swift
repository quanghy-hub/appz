import Foundation
import Testing

@Suite("AppScanner Tests")
struct AppScannerTests {
    private func makeFixture() throws -> URL {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("seek-scan-\(UUID().uuidString)", isDirectory: true)
        let dirs = ["A.app", "Sub/B.app", "C.app/Contents/D.app", "X/Y/E.app", "X/Y/Z/F.app", "A.app/Contents"]
        for dir in dirs {
            try fm.createDirectory(at: root.appendingPathComponent(dir, isDirectory: true), withIntermediateDirectories: true)
        }

        let plist: [String: Any] = ["CFBundleIdentifier": "test.a", "CFBundleName": "A"]
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try data.write(to: root.appendingPathComponent("A.app/Contents/Info.plist"))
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
        #expect(Set(entries.map(\.name)).isSuperset(of: ["A", "B"]))
    }
}
