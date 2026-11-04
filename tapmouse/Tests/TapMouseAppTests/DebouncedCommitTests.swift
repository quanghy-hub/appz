import XCTest

@MainActor
final class DebouncedCommitTests: XCTestCase {
    func testParseAndClampDebouncedIntValue() {
        let range = 10 ... 100

        // Valid
        XCTAssertEqual(parseAndClampDebouncedInt(text: "50", range: range, fallback: 20), 50)

        // Out of range (high)
        XCTAssertEqual(parseAndClampDebouncedInt(text: "500", range: range, fallback: 20), 100)

        // Out of range (low)
        XCTAssertEqual(parseAndClampDebouncedInt(text: "5", range: range, fallback: 20), 10)

        // Non-numeric
        XCTAssertEqual(parseAndClampDebouncedInt(text: "abc", range: range, fallback: 20), 20)

        // Empty
        XCTAssertEqual(parseAndClampDebouncedInt(text: "", range: range, fallback: 20), 20)

        // Formatted with text suffix like "40 ms"
        XCTAssertEqual(parseAndClampDebouncedInt(text: "40 ms", range: range, fallback: 20), 40)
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
