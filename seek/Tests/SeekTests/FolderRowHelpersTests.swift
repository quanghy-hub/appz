import Foundation
import Testing

@Suite("isCopiedEntry")
struct IsCopiedEntryTests {
    let entry = FolderEntry(name: "repo", url: URL(fileURLWithPath: "/Users/testuser/repo"))

    @Test func nilCopiedPathReturnsFalse() {
        #expect(!isCopiedEntry(entry, copiedPath: nil))
    }

    @Test func exactPathMatch() {
        #expect(isCopiedEntry(entry, copiedPath: "/Users/testuser/repo"))
    }

    @Test func quotedPathMatch() {
        #expect(isCopiedEntry(entry, copiedPath: "'/Users/testuser/repo'"))
    }

    @Test func mismatchedPathReturnsFalse() {
        #expect(!isCopiedEntry(entry, copiedPath: "/Users/testuser/other"))
    }

    @Test func quotedMismatchReturnsFalse() {
        #expect(!isCopiedEntry(entry, copiedPath: "'/Users/testuser/other'"))
    }
}

// MARK: - Folder hint row selection

@Suite("folderHint")
struct FolderHintTests {
    @Test func notFolderModeReturnsNil() {
        #expect(folderHint(query: "safari", isIndexing: false, hasResults: false) == nil)
    }

    @Test func slashOnlyWithResultsReturnsNil() {
        #expect(folderHint(query: "/", isIndexing: false, hasResults: true) == nil)
    }

    @Test func slashOnlyIndexingReturnsIndexing() {
        #expect(folderHint(query: "/", isIndexing: true, hasResults: false) == .indexing)
    }

    @Test func slashOnlyNotIndexingNoResultsReturnsTypeAfterSlash() {
        #expect(folderHint(query: "/", isIndexing: false, hasResults: false) == .typeAfterSlash)
    }

    @Test func needleWithResultsReturnsNil() {
        #expect(folderHint(query: "/repo", isIndexing: false, hasResults: true) == nil)
    }

    @Test func needleNoMatchNotIndexingReturnsNoMatch() {
        #expect(folderHint(query: "/xyz", isIndexing: false, hasResults: false) == .noMatch)
    }

    @Test func needleNoMatchIndexingReturnsIndexing() {
        #expect(folderHint(query: "/xyz", isIndexing: true, hasResults: false) == .indexing)
    }
}
