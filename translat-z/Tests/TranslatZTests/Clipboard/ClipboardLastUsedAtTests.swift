import AppKit
@testable import TranslatZ
import XCTest

@MainActor
final class ClipboardLastUsedAtTests: XCTestCase {
    func testMarkUsedDoesNotOverwriteCreatedAtAndSetsLastUsedAt() throws {
        let store = ClipboardHistoryStore(limit: 10, storageDirectory: TestHelpers.temporaryDirectory())
        store.add(.text("First item"))

        guard let first = store.items.first else {
            XCTFail("Item should exist")
            return
        }

        let originalCreatedAt = first.createdAt
        XCTAssertNil(first.lastUsedAt)

        // Wait small amount or let clock advance
        store.markUsed(first)

        guard let updated = store.items.first else {
            XCTFail("Updated item should exist")
            return
        }

        XCTAssertEqual(updated.createdAt, originalCreatedAt, "createdAt must NOT be overwritten")
        XCTAssertNotNil(updated.lastUsedAt, "lastUsedAt must be set")
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(updated.lastUsedAt), originalCreatedAt)
    }

    func testBumpExistingItemDoesNotOverwriteCreatedAtAndSetsLastUsedAt() {
        let store = ClipboardHistoryStore(limit: 10, storageDirectory: TestHelpers.temporaryDirectory())
        store.add(.text("Duplicate item"))

        guard let original = store.items.first else {
            XCTFail("Item should exist")
            return
        }

        let originalCreatedAt = original.createdAt
        XCTAssertNil(original.lastUsedAt)

        store.add(.text("Duplicate item"))

        XCTAssertEqual(store.items.count, 1)
        let bumped = store.items[0]
        XCTAssertEqual(bumped.createdAt, originalCreatedAt, "createdAt must NOT be overwritten on duplicate bump")
        XCTAssertNotNil(bumped.lastUsedAt, "lastUsedAt must be set on duplicate bump")
    }

    func testOrderingUsesEffectiveDateDescending() {
        let store = ClipboardHistoryStore(limit: 10, storageDirectory: TestHelpers.temporaryDirectory())
        store.add(.text("Older item"))
        store.add(.text("Newer item"))

        XCTAssertEqual(store.items[0].text, "Newer item")
        XCTAssertEqual(store.items[1].text, "Older item")

        // Mark older item as used -> its lastUsedAt becomes the newest date
        store.markUsed(store.items[1])

        XCTAssertEqual(store.items[0].text, "Older item", "Older item should be bumped to top because lastUsedAt is newer")
        XCTAssertEqual(store.items[1].text, "Newer item")
    }

    func testPinnedItemsRemainOnTopRegardlessOfLastUsedAt() {
        let store = ClipboardHistoryStore(limit: 10, storageDirectory: TestHelpers.temporaryDirectory())
        store.add(.text("Pinned item"))
        store.togglePin(store.items[0])
        store.add(.text("Unpinned item"))

        XCTAssertTrue(store.items[0].isPinned)
        XCTAssertEqual(store.items[0].text, "Pinned item")

        // Mark unpinned item as used
        store.markUsed(store.items[1])

        // Pinned item must remain at index 0
        XCTAssertEqual(store.items[0].text, "Pinned item")
        XCTAssertTrue(store.items[0].isPinned)
        XCTAssertEqual(store.items[1].text, "Unpinned item")
    }

    func testManifestWithoutLastUsedAtLoadsWithNilLastUsedAt() throws {
        let directory = TestHelpers.temporaryDirectory()
        let manifestURL = directory.appendingPathComponent("manifest.json")
        let json = """
        [
            {
                "id": "\(UUID().uuidString)",
                "kind": "text",
                "origin": "clipboard",
                "createdAt": "2024-01-01T12:00:00Z",
                "preview": "old item 1",
                "isPinned": false,
                "text": "old item 1",
                "contentHash": "hash1"
            },
            {
                "id": "\(UUID().uuidString)",
                "kind": "text",
                "origin": "clipboard",
                "createdAt": "2024-01-01T11:00:00Z",
                "preview": "old item 2",
                "isPinned": false,
                "text": "old item 2",
                "contentHash": "hash2"
            }
        ]
        """
        try json.write(to: manifestURL, atomically: true, encoding: .utf8)

        let store = ClipboardHistoryStore(limit: 10, storageDirectory: directory)
        XCTAssertEqual(store.items.count, 2)
        XCTAssertNil(store.items[0].lastUsedAt)
        XCTAssertNil(store.items[1].lastUsedAt)
        XCTAssertEqual(store.items[0].text, "old item 1")
        XCTAssertEqual(store.items[1].text, "old item 2")
    }
}
