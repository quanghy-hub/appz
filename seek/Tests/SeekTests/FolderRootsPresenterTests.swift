import Testing

@Suite("FolderRootsPresenter.message")
struct FolderRootsPresenterTests {
    private let home = "/Users/huy"

    // MARK: - Single results

    @Test func addedAloneReturnsNil() {
        // Single .added → clean success, no status text needed
        let result = FolderRootsPresenter.message(for: [.added], home: home)
        #expect(result == nil)
    }

    @Test func duplicateReturnsMessage() {
        let result = FolderRootsPresenter.message(for: [.duplicate], home: home)
        #expect(result == "Thư mục đã có trong danh sách")
    }

    @Test func coveredByExistingReturnsAbbreviatedPath() {
        let result = FolderRootsPresenter.message(for: [.coveredByExisting("/Users/huy/repo")], home: home)
        #expect(result == "Đã nằm trong ~/repo")
    }

    @Test func coveredByExistingOutsideHomeShowsRawPath() {
        let result = FolderRootsPresenter.message(for: [.coveredByExisting("/Applications")], home: home)
        #expect(result == "Đã nằm trong /Applications")
    }

    @Test func replacedChildrenShowsCount() {
        let result = FolderRootsPresenter.message(for: [.replacedChildren(["/a/b", "/a/c"])], home: home)
        #expect(result == "Đã gộp 2 thư mục con")
    }

    @Test func replacedOneChildShowsOne() {
        let result = FolderRootsPresenter.message(for: [.replacedChildren(["/a/b"])], home: home)
        #expect(result == "Đã gộp 1 thư mục con")
    }

    @Test func notADirectoryReturnsMessage() {
        let result = FolderRootsPresenter.message(for: [.notADirectory], home: home)
        #expect(result == "Không phải thư mục")
    }

    // MARK: - Multiple results joined with " · "

    @Test func addedPlusDuplicateJoined() {
        let result = FolderRootsPresenter.message(for: [.added, .duplicate], home: home)
        #expect(result == "Đã thêm · Thư mục đã có trong danh sách")
    }

    @Test func multipleDistinctMessagesJoined() {
        let changes: [FolderRootChange] = [.added, .duplicate, .notADirectory]
        let result = FolderRootsPresenter.message(for: changes, home: home)
        #expect(result == "Đã thêm · Thư mục đã có trong danh sách · Không phải thư mục")
    }

    // MARK: - De-duplication

    @Test func duplicateMessagesDeduped() {
        let result = FolderRootsPresenter.message(for: [.duplicate, .duplicate], home: home)
        #expect(result == "Thư mục đã có trong danh sách")
    }

    @Test func coveredBySamePathDeduped() {
        let changes: [FolderRootChange] = [
            .coveredByExisting("/Users/huy/repo"),
            .coveredByExisting("/Users/huy/repo")
        ]
        let result = FolderRootsPresenter.message(for: changes, home: home)
        #expect(result == "Đã nằm trong ~/repo")
    }

    @Test func coveredByDifferentPathsNotDeduped() {
        let changes: [FolderRootChange] = [
            .coveredByExisting("/Users/huy/repo"),
            .coveredByExisting("/Users/huy/data")
        ]
        let result = FolderRootsPresenter.message(for: changes, home: home)
        #expect(result == "Đã nằm trong ~/repo · Đã nằm trong ~/data")
    }

    // MARK: - Edge cases

    @Test func emptyChangesReturnsNil() {
        let result = FolderRootsPresenter.message(for: [], home: home)
        #expect(result == nil)
    }

    @Test func allAddedReturnsNil() {
        let result = FolderRootsPresenter.message(for: [.added, .added, .added], home: home)
        #expect(result == nil)
    }
}
