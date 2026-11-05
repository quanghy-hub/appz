import AppKit
@testable import TranslatZ
import XCTest

@MainActor
final class UIDebugCaptureViewLogicTests: XCTestCase {
    func testNextIssueNumber() {
        XCTAssertEqual(UIDebugCaptureViewLogic.nextIssueNumber(from: []), 1)

        let issues = [
            UIDebugIssue(number: 1),
            UIDebugIssue(number: 5),
            UIDebugIssue(number: 3)
        ]
        XCTAssertEqual(UIDebugCaptureViewLogic.nextIssueNumber(from: issues), 6)
    }

    func testAddingIssue() {
        let issue1 = UIDebugIssue(number: 1)
        let (updated, newIssue) = UIDebugCaptureViewLogic.addingIssue(to: [issue1])

        XCTAssertEqual(updated.count, 2)
        XCTAssertEqual(newIssue.number, 2)
        XCTAssertEqual(updated.last?.id, newIssue.id)
    }

    func testRenumberedIssues() {
        let issueA = UIDebugIssue(number: 10)
        let issueB = UIDebugIssue(number: 25)
        let renumbered = UIDebugCaptureViewLogic.renumberedIssues([issueA, issueB])

        XCTAssertEqual(renumbered.count, 2)
        XCTAssertEqual(renumbered[0].number, 1)
        XCTAssertEqual(renumbered[0].id, issueA.id)
        XCTAssertEqual(renumbered[1].number, 2)
        XCTAssertEqual(renumbered[1].id, issueB.id)
    }

    func testRemovingSelectedIssueGuards() {
        let issue1 = UIDebugIssue(number: 1)

        // Count <= 1 returns nil
        let resultSingle = UIDebugCaptureViewLogic.removingSelectedIssue(
            selectedIssueID: issue1.id,
            from: [issue1]
        )
        XCTAssertNil(resultSingle)

        // selectedIssueID == nil returns nil
        let issue2 = UIDebugIssue(number: 2)
        let resultNilID = UIDebugCaptureViewLogic.removingSelectedIssue(
            selectedIssueID: nil,
            from: [issue1, issue2]
        )
        XCTAssertNil(resultNilID)
    }

    func testRemovingSelectedIssueSuccess() {
        let issue1 = UIDebugIssue(number: 1)
        let issue2 = UIDebugIssue(number: 2)
        let issue3 = UIDebugIssue(number: 3)

        // Remove the middle issue
        let result = UIDebugCaptureViewLogic.removingSelectedIssue(
            selectedIssueID: issue2.id,
            from: [issue1, issue2, issue3]
        )

        XCTAssertNotNil(result)
        guard let (remaining, newSelectedID) = result else { return }
        XCTAssertEqual(remaining.count, 2)
        XCTAssertEqual(remaining[0].id, issue1.id)
        XCTAssertEqual(remaining[0].number, 1)
        XCTAssertEqual(remaining[1].id, issue3.id)
        XCTAssertEqual(remaining[1].number, 2) // Renumbered!
        XCTAssertEqual(newSelectedID, issue1.id)
    }

    func testOrderedIssuesForDraft() {
        let emptyIssue = UIDebugIssue(number: 1)
        let rectIssue = UIDebugIssue(number: 3, normalizedRect: CGRect(x: 0, y: 0, width: 0.1, height: 0.1))
        let noteIssue = UIDebugIssue(number: 2, note: "Something wrong")

        let ordered = UIDebugCaptureViewLogic.orderedIssuesForDraft(from: [emptyIssue, rectIssue, noteIssue])
        XCTAssertEqual(ordered.count, 2)
        XCTAssertEqual(ordered[0].number, 2)
        XCTAssertEqual(ordered[1].number, 3)

        // When all issues lack metadata and rect, falls back to original list
        let fallback = UIDebugCaptureViewLogic.orderedIssuesForDraft(from: [emptyIssue])
        XCTAssertEqual(fallback.count, 1)
        XCTAssertEqual(fallback[0].id, emptyIssue.id)
    }

    func testMakeDraft() {
        let image = NSImage(size: NSSize(width: 40, height: 40))
        let issue = UIDebugIssue(number: 1, note: "Draft note")
        let draft = UIDebugCaptureViewLogic.makeDraft(image: image, issues: [issue])

        XCTAssertEqual(draft.image.size, image.size)
        XCTAssertEqual(draft.issues.count, 1)
        XCTAssertEqual(draft.issues[0].note, "Draft note")
    }

    func testPrepareCompositeContentNilImage() {
        let result = UIDebugCaptureViewLogic.prepareCompositeContent(
            image: nil,
            issues: [UIDebugIssue(number: 1)]
        )
        XCTAssertNil(result)
    }

    func testPrepareCompositeContentRendererFailure() {
        let image = NSImage(size: NSSize(width: 10, height: 10))
        let result = UIDebugCaptureViewLogic.prepareCompositeContent(
            image: image,
            issues: [UIDebugIssue(number: 1)],
            renderer: { _ in nil }
        )
        XCTAssertNil(result)
    }

    func testPrepareCompositeContentSuccess() {
        let image = NSImage(size: NSSize(width: 10, height: 10))
        let renderedData = Data([0xDE, 0xAD, 0xBE, 0xEF])
        let result = UIDebugCaptureViewLogic.prepareCompositeContent(
            image: image,
            issues: [UIDebugIssue(number: 1, note: "Valid note")],
            renderer: { draft in
                (image: draft.image, data: renderedData)
            }
        )

        XCTAssertNotNil(result)
        if case let .image(resImage, resData) = result {
            XCTAssertEqual(resImage.size, image.size)
            XCTAssertEqual(resData, renderedData)
        } else {
            XCTFail("Expected .image clipboard content")
        }
    }

    func testResolveCaptureCompletionCanceled() {
        let currentIssues = [UIDebugIssue(number: 1)]
        let result = UIDebugCaptureViewLogic.resolveCaptureCompletion(nil, currentIssues: currentIssues)

        XCTAssertNil(result.image)
        XCTAssertEqual(result.message, "Capture canceled")
        XCTAssertTrue(result.shouldBeep)
        XCTAssertEqual(result.issues, currentIssues)
        XCTAssertEqual(result.selectedIssueID, currentIssues[0].id)
    }

    func testResolveCaptureCompletionSuccessNonEmptyIssues() {
        let currentIssues = [UIDebugIssue(number: 1), UIDebugIssue(number: 2)]
        let testImage = NSImage(size: NSSize(width: 100, height: 100))
        let result = UIDebugCaptureViewLogic.resolveCaptureCompletion(
            (image: testImage, data: nil),
            currentIssues: currentIssues
        )

        XCTAssertNotNil(result.image)
        XCTAssertEqual(result.message, "Captured")
        XCTAssertFalse(result.shouldBeep)
        XCTAssertEqual(result.issues, currentIssues)
        XCTAssertEqual(result.selectedIssueID, currentIssues[0].id)
    }

    func testResolveCaptureCompletionSuccessEmptyIssuesFallback() {
        let testImage = NSImage(size: NSSize(width: 100, height: 100))
        let result = UIDebugCaptureViewLogic.resolveCaptureCompletion(
            (image: testImage, data: nil),
            currentIssues: []
        )

        XCTAssertNotNil(result.image)
        XCTAssertEqual(result.message, "Captured")
        XCTAssertFalse(result.shouldBeep)
        XCTAssertEqual(result.issues.count, 1)
        XCTAssertEqual(result.issues[0].number, 1)
        XCTAssertEqual(result.selectedIssueID, result.issues[0].id)
    }
}
