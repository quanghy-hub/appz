import Foundation
import Testing

@Suite("FolderEntry")
struct FolderEntryTests {
    @Test func idIsPath() {
        let url = URL(fileURLWithPath: "/Users/huy/repo")
        let entry = FolderEntry(name: "repo", url: url)
        #expect(entry.id == "/Users/huy/repo")
    }

    @Test func displayPathAbbreviatesHome() {
        let url = URL(fileURLWithPath: "/Users/huy/repo/appz")
        let entry = FolderEntry(name: "appz", url: url)
        #expect(entry.displayPath(home: "/Users/huy") == "~/repo/appz")
    }

    @Test func displayPathReturnsTildeForHome() {
        let url = URL(fileURLWithPath: "/Users/huy")
        let entry = FolderEntry(name: "huy", url: url)
        #expect(entry.displayPath(home: "/Users/huy") == "~")
    }

    @Test func displayPathLeavesNonHomePaths() {
        let url = URL(fileURLWithPath: "/tmp/data")
        let entry = FolderEntry(name: "data", url: url)
        #expect(entry.displayPath(home: "/Users/huy") == "/tmp/data")
    }

    @Test func hashableAndEquatable() {
        let url = URL(fileURLWithPath: "/Users/huy/repo")
        let a = FolderEntry(name: "repo", url: url)
        let b = FolderEntry(name: "repo", url: url)
        #expect(a == b)
        var set = Set<FolderEntry>()
        set.insert(a)
        set.insert(b)
        #expect(set.count == 1)
    }
}
