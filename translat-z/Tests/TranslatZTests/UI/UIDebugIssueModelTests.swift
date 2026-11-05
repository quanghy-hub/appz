import AppKit
import SwiftUI
@testable import TranslatZ
import XCTest

@MainActor
final class UIDebugIssueModelTests: XCTestCase {
    func testUIDebugIssueDefaults() {
        let issue = UIDebugIssue(number: 1)
        XCTAssertEqual(issue.number, 1)
        XCTAssertNil(issue.normalizedRect)
        XCTAssertEqual(issue.note, "")
        XCTAssertFalse(issue.hasVisibleMetadata)
    }

    func testUIDebugIssueCustomValues() {
        let customID = UUID()
        let rect = CGRect(x: 0.1, y: 0.2, width: 0.3, height: 0.4)
        let issue = UIDebugIssue(
            id: customID,
            number: 42,
            normalizedRect: rect,
            note: "Bug note"
        )

        XCTAssertEqual(issue.id, customID)
        XCTAssertEqual(issue.number, 42)
        XCTAssertEqual(issue.normalizedRect, rect)
        XCTAssertEqual(issue.note, "Bug note")
        XCTAssertTrue(issue.hasVisibleMetadata)
    }

    func testUIDebugIssueHasVisibleMetadataWhitespaceOnly() {
        let whitespaceIssue = UIDebugIssue(number: 2, note: "   \n\t  ")
        XCTAssertFalse(whitespaceIssue.hasVisibleMetadata)
    }

    func testUIDebugCaptureDraftInitialization() {
        let image = NSImage(size: NSSize(width: 100, height: 100))
        let issue1 = UIDebugIssue(number: 1, note: "First")
        let issue2 = UIDebugIssue(number: 2, note: "Second")
        let draft = UIDebugCaptureDraft(image: image, issues: [issue1, issue2])

        XCTAssertEqual(draft.image.size, image.size)
        XCTAssertEqual(draft.issues.count, 2)
        XCTAssertEqual(draft.issues[0].number, 1)
        XCTAssertEqual(draft.issues[1].number, 2)
    }

    func testUIDebugIssueEditorHostingLayout() {
        var issue = UIDebugIssue(number: 5, note: "Text editing area")
        let binding = Binding(
            get: { issue },
            set: { issue = $0 }
        )

        let editorView = UIDebugIssueEditor(issue: binding)
        let hostingView = NSHostingView(rootView: editorView)
        hostingView.frame = NSRect(x: 0, y: 0, width: 300, height: 400)
        hostingView.layout()

        XCTAssertNotNil(hostingView)
        XCTAssertEqual(hostingView.frame.size.width, 300)
        XCTAssertEqual(hostingView.frame.size.height, 400)
    }
}
