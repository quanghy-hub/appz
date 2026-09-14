import AppKit
@testable import TranslatZ
import XCTest

final class PasteboardSnapshotTests: XCTestCase {
    func testPasteboardSnapshotRestoresOriginalItems() {
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("TranslatZTests-\(UUID().uuidString)"))
        pasteboard.clearContents()
        pasteboard.setString("Original", forType: .string)

        let snapshot = PasteboardSnapshot(pasteboard: pasteboard)
        pasteboard.clearContents()
        pasteboard.setString("Temporary", forType: .string)

        snapshot.restore()

        XCTAssertEqual(pasteboard.string(forType: .string), "Original")
    }
}
