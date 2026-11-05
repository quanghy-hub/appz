import XCTest

final class CredentialDraftTests: XCTestCase {
    // MARK: - Initialisation

    func testInit_textEqualsCommitted() {
        let draft = CredentialDraft(committed: "abc")
        XCTAssertEqual(draft.text, "abc")
        XCTAssertEqual(draft.committed, "abc")
    }

    func testInit_emptyString() {
        let draft = CredentialDraft(committed: "")
        XCTAssertEqual(draft.text, "")
        XCTAssertEqual(draft.committed, "")
    }

    // MARK: - isDirty

    func testIsDirty_falseAfterInit() {
        let draft = CredentialDraft(committed: "abc")
        XCTAssertFalse(draft.isDirty)
    }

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

    func testCommit_whenDirty_updatesCommitted() {
        var draft = CredentialDraft(committed: "old")
        draft.text = "new"
        draft.commit()
        XCTAssertEqual(draft.committed, "new")
    }

    func testCommit_whenDirty_leavesTextUnchanged() {
        var draft = CredentialDraft(committed: "old")
        draft.text = "new"
        draft.commit()
        XCTAssertEqual(draft.text, "new")
    }

    func testCommit_whenDirty_isDirtyFalseAfterwards() {
        var draft = CredentialDraft(committed: "old")
        draft.text = "new"
        draft.commit()
        XCTAssertFalse(draft.isDirty)
    }

    func testCommit_whenNotDirty_returnsNil() {
        var draft = CredentialDraft(committed: "same")
        let result = draft.commit()
        XCTAssertNil(result)
    }

    func testCommit_whenNotDirty_committedUnchanged() {
        var draft = CredentialDraft(committed: "same")
        draft.commit()
        XCTAssertEqual(draft.committed, "same")
    }

    func testCommit_consecutiveDirtyCommits() {
        var draft = CredentialDraft(committed: "v1")
        draft.text = "v2"
        draft.commit()
        draft.text = "v3"
        let result = draft.commit()
        XCTAssertEqual(result, "v3")
        XCTAssertEqual(draft.committed, "v3")
        XCTAssertFalse(draft.isDirty)
    }

    // MARK: - reset(to:)

    func testReset_setsTextAndCommitted() {
        var draft = CredentialDraft(committed: "old")
        draft.text = "dirty"
        draft.reset(to: "fresh")
        XCTAssertEqual(draft.text, "fresh")
        XCTAssertEqual(draft.committed, "fresh")
    }

    func testReset_clearsDirty() {
        var draft = CredentialDraft(committed: "old")
        draft.text = "dirty"
        draft.reset(to: "fresh")
        XCTAssertFalse(draft.isDirty)
    }

    func testReset_toSameValue() {
        var draft = CredentialDraft(committed: "same")
        draft.reset(to: "same")
        XCTAssertEqual(draft.text, "same")
        XCTAssertFalse(draft.isDirty)
    }

    // MARK: - Equatable

    func testEquatable_sameValues() {
        let a = CredentialDraft(committed: "x")
        let b = CredentialDraft(committed: "x")
        XCTAssertEqual(a, b)
    }

    func testEquatable_differentText() {
        var a = CredentialDraft(committed: "x")
        a.text = "y"
        let b = CredentialDraft(committed: "x")
        XCTAssertNotEqual(a, b)
    }

    func testEquatable_differentCommitted() {
        let a = CredentialDraft(committed: "x")
        let b = CredentialDraft(committed: "y")
        XCTAssertNotEqual(a, b)
    }
}
