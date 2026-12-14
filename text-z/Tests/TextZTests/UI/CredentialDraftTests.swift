import XCTest

final class CredentialDraftTests: XCTestCase {
    // MARK: - Initialisation

    // MARK: - isDirty

    func testIsDirty_trueAfterTextChange() {
        var draft = CredentialDraft(committed: "abc")
        draft.text = "xyz"
        XCTAssertTrue(draft.isDirty)
    }

    func testIsDirty_falseWhenTextRestoredToCommitted() {
        var draft = CredentialDraft(committed: "abc")
        draft.text = "xyz"
        draft.text = "abc"
        XCTAssertFalse(draft.isDirty)
    }

    // MARK: - commit()

    func testCommit_whenDirty_returnsNewText() {
        var draft = CredentialDraft(committed: "old")
        draft.text = "new"
        let result = draft.commit()
        XCTAssertEqual(result, "new")
    }

    // MARK: - reset(to:)

    func testReset_clearsDirty() {
        var draft = CredentialDraft(committed: "old")
        draft.text = "dirty"
        draft.reset(to: "fresh")
        XCTAssertFalse(draft.isDirty)
    }

    // MARK: - Equatable

}
