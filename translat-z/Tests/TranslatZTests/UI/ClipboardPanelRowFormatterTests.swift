import Foundation
@testable import TranslatZ
import XCTest

final class ClipboardPanelRowFormatterTests: XCTestCase {
    private func makeItem(
        kind: ClipboardHistoryKind = .text,
        preview: String = "preview",
        text: String? = nil
    ) -> ClipboardHistoryItem {
        ClipboardHistoryItem(
            id: UUID(),
            kind: kind,
            origin: .clipboard,
            createdAt: Date(),
            preview: preview,
            isPinned: false,
            text: text,
            imageFileName: nil,
            imageWidth: nil,
            imageHeight: nil,
            filePath: nil,
            contentHash: UUID().uuidString
        )
    }

    func testNonTextKindReturnsPreviewDirectly() {
        let imageItem = makeItem(kind: .image, preview: "photo.png", text: "ignored long text " + String(repeating: "a", count: 200))
        let fileItem = makeItem(kind: .file, preview: "doc.pdf")
        let folderItem = makeItem(kind: .folder, preview: "myFolder")

        XCTAssertEqual(ClipboardHistoryRowFormatter.displayText(for: imageItem), "photo.png")
        XCTAssertEqual(ClipboardHistoryRowFormatter.displayText(for: fileItem), "doc.pdf")
        XCTAssertEqual(ClipboardHistoryRowFormatter.displayText(for: folderItem), "myFolder")
    }

    func testTextUnderOrEqual80CharsNotTruncated() {
        let exact80 = String(repeating: "x", count: 80)
        let item80 = makeItem(kind: .text, preview: exact80, text: exact80)

        XCTAssertFalse(ClipboardHistoryRowFormatter.isLongText(for: item80))
        XCTAssertEqual(ClipboardHistoryRowFormatter.displayText(for: item80), exact80)

        let shortItem = makeItem(kind: .text, preview: "Short text", text: "Short text")
        XCTAssertFalse(ClipboardHistoryRowFormatter.isLongText(for: shortItem))
        XCTAssertEqual(ClipboardHistoryRowFormatter.displayText(for: shortItem), "Short text")
    }

    func testTextOver80CharsTruncatedWithEllipsis() {
        let exactly81 = String(repeating: "a", count: 81)
        let item81 = makeItem(kind: .text, preview: exactly81, text: exactly81)

        XCTAssertTrue(ClipboardHistoryRowFormatter.isLongText(for: item81))
        let expected81 = String(repeating: "a", count: 77) + "..."
        XCTAssertEqual(ClipboardHistoryRowFormatter.displayText(for: item81), expected81)

        // Large string (100k chars) should be bounded and not slow
        let largeString = String(repeating: "b", count: 100_000)
        let largeItem = makeItem(kind: .text, preview: "preview", text: largeString)

        XCTAssertTrue(ClipboardHistoryRowFormatter.isLongText(for: largeItem))
        let expectedLarge = String(repeating: "b", count: 77) + "..."
        XCTAssertEqual(ClipboardHistoryRowFormatter.displayText(for: largeItem), expectedLarge)
    }

    func testFallbackToPreviewWhenTextIsNil() {
        let itemNilText = makeItem(kind: .text, preview: "fallback preview", text: nil)
        XCTAssertFalse(ClipboardHistoryRowFormatter.isLongText(for: itemNilText))
        XCTAssertEqual(ClipboardHistoryRowFormatter.displayText(for: itemNilText), "fallback preview")
    }
}
