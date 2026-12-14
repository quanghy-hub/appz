import XCTest

@MainActor
final class DebouncedCommitTests: XCTestCase {
    // #15: parseAndClampDebouncedInt deleted — commit semantics via debouncedIntCommit.
    func testDebouncedIntCommitValue() {
        let range = 10 ... 100
        XCTAssertEqual(debouncedIntCommit(text: "50", range: range, current: 20), .value(50))
        XCTAssertEqual(debouncedIntCommit(text: "500", range: range, current: 20), .value(100))
        XCTAssertEqual(debouncedIntCommit(text: "5", range: range, current: 20), .value(10))
        XCTAssertEqual(debouncedIntCommit(text: "abc", range: range, current: 20), .invalid)
        XCTAssertEqual(debouncedIntCommit(text: "", range: range, current: 20), .invalid)
        XCTAssertEqual(debouncedIntCommit(text: "40 ms", range: range, current: 20), .invalid)
    }

    func testShouldCommitDebouncedFieldOnDisappear() {
        XCTAssertTrue(
            shouldCommitDebouncedFieldOnDisappear(hasPendingWorkItem: true),
            "Pending debounce work item must be committed on disappear to prevent lost edits"
        )
        XCTAssertFalse(
            shouldCommitDebouncedFieldOnDisappear(hasPendingWorkItem: false),
            "No pending debounce work item does not need a commit"
        )
    }
}
