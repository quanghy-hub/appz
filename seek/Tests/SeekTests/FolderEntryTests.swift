import Foundation
import Testing

@Suite("FolderEntry")
struct FolderEntryTests {
    @Test func idIsPath() {
        let url = URL(fileURLWithPath: "/Users/huy/repo")
        let entry = FolderEntry(name: "repo", url: url)
        #expect(entry.id == "/Users/huy/repo")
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
