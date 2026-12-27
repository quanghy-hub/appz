import AppKit
import XCTest

final class PasteboardSnapshotTests: XCTestCase {
    func testPasteboardSnapshotRestoresOriginalItems() {
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("TextZTests-\(UUID().uuidString)"))
        pasteboard.clearContents()
        pasteboard.setString("Original", forType: .string)

        let snapshot = PasteboardSnapshot(pasteboard: pasteboard)
        pasteboard.clearContents()
        pasteboard.setString("Temporary", forType: .string)

        snapshot.restore()

        XCTAssertEqual(pasteboard.string(forType: .string), "Original")
    }

    func testRestoreIfUnchangedRespectsExternalChange() {
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("TextZTests-\(UUID().uuidString)"))
        pasteboard.clearContents()
        pasteboard.setString("Original", forType: .string)

        let snapshot = PasteboardSnapshot(pasteboard: pasteboard)
        pasteboard.clearContents()
        pasteboard.setString("Temporary", forType: .string)
        let borrowedChangeCount = pasteboard.changeCount

        pasteboard.clearContents()
        pasteboard.setString("UserCopiedLater", forType: .string)

        XCTAssertFalse(snapshot.restoreIfUnchanged(expectedChangeCount: borrowedChangeCount))
        XCTAssertEqual(pasteboard.string(forType: .string), "UserCopiedLater")
    }

    func testRestoreIfUnchangedRestoresWhenCountMatches() {
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("TextZTests-\(UUID().uuidString)"))
        pasteboard.clearContents()
        pasteboard.setString("Original", forType: .string)

        let snapshot = PasteboardSnapshot(pasteboard: pasteboard)
        pasteboard.clearContents()
        pasteboard.setString("Temporary", forType: .string)
        let borrowedChangeCount = pasteboard.changeCount

        XCTAssertTrue(snapshot.restoreIfUnchanged(expectedChangeCount: borrowedChangeCount))
        XCTAssertEqual(pasteboard.string(forType: .string), "Original")
    }
}
