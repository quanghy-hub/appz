import AppKit
@testable import TranslatZ
import XCTest

final class ClipboardTruncationTests: XCTestCase {
    func testTextLongerThan50000CharactersIsTruncatedWithoutMarker() {
        let longText = String(repeating: "a", count: 60000)
        let normalized = ClipboardHistoryItemFactory.normalizedText(longText)

        XCTAssertEqual(normalized?.count, 50000)
        XCTAssertFalse(normalized?.contains("text truncated") ?? true)

        let item = ClipboardHistoryItemFactory.textItem(text: longText, origin: .clipboard)
        XCTAssertEqual(item.text?.count, 50000)
        XCTAssertEqual(item.text, String(repeating: "a", count: 50000))
        XCTAssertTrue(item.isTruncated)
        XCTAssertFalse(item.text?.contains("text truncated") ?? true)
        XCTAssertTrue(item.preview.hasSuffix("..."))
    }

    func testTextShorterThan50000CharactersIsNotTruncated() {
        let text = "Short clipboard text"
        let item = ClipboardHistoryItemFactory.textItem(text: text, origin: .clipboard)

        XCTAssertEqual(item.text, text)
        XCTAssertFalse(item.isTruncated)
    }

    func testDecodingItemWithoutIsTruncatedDefaultsToFalse() throws {
        let json = Data("""
        {
            "id": "\(UUID().uuidString)",
            "kind": "text",
            "origin": "clipboard",
            "createdAt": "2024-01-01T00:00:00Z",
            "preview": "hello",
            "isPinned": false,
            "text": "hello",
            "contentHash": "dummy"
        }
        """.utf8)

        let item = try JSONDecoder.clipboardHistory.decode(ClipboardHistoryItem.self, from: json)
        XCTAssertFalse(item.isTruncated)
    }

    @MainActor
    func testStoreTextTruncation() {
        let store = ClipboardHistoryStore(limit: 10, storageDirectory: TestHelpers.temporaryDirectory())
        let longText = String(repeating: "x", count: 50005)
        store.add(.text(longText))
        XCTAssertEqual(store.items.count, 1)
        XCTAssertEqual(store.items[0].text?.count, 50000)
        XCTAssertTrue(store.items[0].isTruncated)
    }
}
