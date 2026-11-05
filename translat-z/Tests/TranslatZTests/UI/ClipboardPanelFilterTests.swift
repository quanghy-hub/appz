import Foundation
@testable import TranslatZ
import XCTest

final class ClipboardPanelFilterTests: XCTestCase {
    private func makeItem(
        kind: ClipboardHistoryKind = .text,
        preview: String = "preview",
        text: String? = nil,
        isPinned: Bool = false
    ) -> ClipboardHistoryItem {
        ClipboardHistoryItem(
            id: UUID(),
            kind: kind,
            origin: .clipboard,
            createdAt: Date(),
            preview: preview,
            isPinned: isPinned,
            text: text,
            imageFileName: nil,
            imageWidth: nil,
            imageHeight: nil,
            filePath: nil,
            contentHash: UUID().uuidString
        )
    }

    func testFilterMatchesKind() {
        let textItem = makeItem(kind: .text, preview: "hello")
        let imageItem = makeItem(kind: .image, preview: "photo")
        let fileItem = makeItem(kind: .file, preview: "file.txt")
        let folderItem = makeItem(kind: .folder, preview: "folder")

        let items = [textItem, imageItem, fileItem, folderItem]

        let textFilter = ClipboardItemFilter(filter: .text)
        XCTAssertEqual(textFilter.filter(items), [textItem])

        let imageFilter = ClipboardItemFilter(filter: .images)
        XCTAssertEqual(imageFilter.filter(items), [imageItem])

        let fileFilter = ClipboardItemFilter(filter: .file)
        XCTAssertEqual(fileFilter.filter(items), [fileItem])

        let folderFilter = ClipboardItemFilter(filter: .folder)
        XCTAssertEqual(folderFilter.filter(items), [folderItem])

        let nilFilter = ClipboardItemFilter(filter: nil)
        XCTAssertEqual(nilFilter.filter(items), items)
    }

    func testFilterMatchesSearchText() {
        let item1 = makeItem(preview: "Quick brown fox", text: "jumped over the lazy dog")
        let item2 = makeItem(preview: "Hello world", text: "testing swift")
        let item3 = makeItem(preview: "Another item", text: nil)

        let items = [item1, item2, item3]

        let searchFox = ClipboardItemFilter(searchText: "fox")
        XCTAssertEqual(searchFox.filter(items), [item1])

        let searchLazy = ClipboardItemFilter(searchText: "LAZY")
        XCTAssertEqual(searchLazy.filter(items), [item1])

        let searchSwift = ClipboardItemFilter(searchText: "swift")
        XCTAssertEqual(searchSwift.filter(items), [item2])

        let searchEmpty = ClipboardItemFilter(searchText: "  ")
        XCTAssertEqual(searchEmpty.filter(items), items)

        let searchNone = ClipboardItemFilter(searchText: "nonexistent")
        XCTAssertTrue(searchNone.filter(items).isEmpty)
    }

    func testFilterMatchesDirectly() {
        let textItem = makeItem(kind: .text, preview: "Hello Swift", text: "Some swift code", isPinned: true)
        let filter = ClipboardItemFilter(searchText: "swift", kind: .text, pinned: true)
        XCTAssertTrue(filter.matches(textItem))

        let nonMatchingKind = ClipboardItemFilter(kind: .image)
        XCTAssertFalse(nonMatchingKind.matches(textItem))

        let nonMatchingPin = ClipboardItemFilter(pinned: false)
        XCTAssertFalse(nonMatchingPin.matches(textItem))

        let nonMatchingQuery = ClipboardItemFilter(searchText: "python")
        XCTAssertFalse(nonMatchingQuery.matches(textItem))

        let matchByPreview = ClipboardItemFilter(searchText: "hello")
        XCTAssertTrue(matchByPreview.matches(textItem))

        let matchByTextOnly = makeItem(kind: .text, preview: "Title", text: "keyword here", isPinned: false)
        XCTAssertTrue(ClipboardItemFilter(searchText: "keyword").matches(matchByTextOnly))
    }

    func testFilterMatchesPinned() {
        let pinned = makeItem(preview: "pinned", isPinned: true)
        let unpinned = makeItem(preview: "unpinned", isPinned: false)
        let items = [pinned, unpinned]

        let pinnedOnlyFilter = ClipboardItemFilter(pinned: true)
        XCTAssertEqual(pinnedOnlyFilter.filter(items), [pinned])

        let unpinnedFilter = ClipboardItemFilter(pinned: false)
        XCTAssertEqual(unpinnedFilter.filter(items), [unpinned])

        let allFilter = ClipboardItemFilter(pinned: nil)
        XCTAssertEqual(allFilter.filter(items), items)
    }

    func testSelectionLookup() {
        let item1 = makeItem(preview: "1")
        let item2 = makeItem(preview: "2")
        let item3 = makeItem(preview: "3")
        let items = [item1, item2, item3]

        let selectedIDs = [item2.id, item1.id]
        let lookup = ClipboardSelectionLookup(selectedItemIDs: selectedIDs)

        XCTAssertEqual(lookup.selectionNumber(for: item2.id), 1)
        XCTAssertEqual(lookup.selectionNumber(for: item1.id), 2)
        XCTAssertNil(lookup.selectionNumber(for: item3.id))

        let selectedItems = ClipboardSelectionLookup.selectedItems(from: items, selectedIDs: selectedIDs)
        XCTAssertEqual(selectedItems, [item2, item1])

        // Test item-based selection number
        XCTAssertEqual(lookup.selectionNumber(for: item2), 1)
        XCTAssertEqual(lookup.selectionNumber(for: item1), 2)
        XCTAssertNil(lookup.selectionNumber(for: item3))

        // Test duplicate items handling in selectedItems
        let duplicateItems = [item1, item1, item2]
        let deduplicated = ClipboardSelectionLookup.selectedItems(from: duplicateItems, selectedIDs: [item1.id])
        XCTAssertEqual(deduplicated, [item1])
    }

    func testSelectionLookupEmpty() {
        let item1 = makeItem(preview: "1")
        let lookup = ClipboardSelectionLookup(selectedItemIDs: [])
        XCTAssertNil(lookup.selectionNumber(for: item1.id))
        XCTAssertTrue(ClipboardSelectionLookup.selectedItems(from: [item1], selectedIDs: []).isEmpty)
    }

    @MainActor
    func testClipboardPanelTranslationRequestReceivesText() {
        var receivedViaClosure: String?
        var receivedViaSubject: String?

        ClipboardPanel.onRequestTranslation = { text in
            receivedViaClosure = text
        }
        let cancellable = ClipboardPanel.translationRequests.sink { text in
            receivedViaSubject = text
        }
        defer {
            ClipboardPanel.onRequestTranslation = nil
            cancellable.cancel()
        }

        ClipboardPanel.onRequestTranslation?("confidential text")
        ClipboardPanel.translationRequests.send("secret note")

        XCTAssertEqual(receivedViaClosure, "confidential text")
        XCTAssertEqual(receivedViaSubject, "secret note")
    }
}
