import AppKit
@testable import TranslatZ
import XCTest

final class ClipboardPanelBatchPasteTests: XCTestCase {
    private func makeItem(preview: String = "test") -> ClipboardHistoryItem {
        ClipboardHistoryItem(
            id: UUID(),
            kind: .text,
            origin: .clipboard,
            createdAt: Date(),
            preview: preview,
            isPinned: false,
            text: preview,
            imageFileName: nil,
            imageWidth: nil,
            imageHeight: nil,
            filePath: nil,
            contentHash: UUID().uuidString
        )
    }

    func testBatchPasteSequencingTable() {
        let dummyImage = NSImage(size: NSSize(width: 10, height: 10))
        let dummyData = Data([0x01, 0x02])
        let dummyURL = URL(fileURLWithPath: "/tmp/test.txt")

        struct TestCase {
            let name: String
            let contents: [ClipboardContent]
            let expectedSequential: Bool
        }

        let table: [TestCase] = [
            TestCase(name: "Empty contents", contents: [], expectedSequential: false),
            TestCase(name: "Single text item", contents: [.text("hello")], expectedSequential: false),
            TestCase(name: "Single file item", contents: [.fileURL(dummyURL, isDirectory: false)], expectedSequential: false),
            TestCase(name: "Single image item", contents: [.image(dummyImage, dummyData)], expectedSequential: false),
            TestCase(name: "Multiple text items", contents: [.text("a"), .text("b"), .text("c")], expectedSequential: false),
            TestCase(
                name: "Multiple file URLs",
                contents: [.fileURL(dummyURL, isDirectory: false), .fileURL(dummyURL, isDirectory: false)],
                expectedSequential: false
            ),
            TestCase(name: "Multiple image items", contents: [.image(dummyImage, dummyData), .image(dummyImage, dummyData)], expectedSequential: true),
            TestCase(name: "Mixed text and image", contents: [.text("a"), .image(dummyImage, dummyData)], expectedSequential: true),
            TestCase(name: "Mixed file and text", contents: [.fileURL(dummyURL, isDirectory: false), .text("a")], expectedSequential: true),
            TestCase(name: "Mixed file and image", contents: [.fileURL(dummyURL, isDirectory: false), .image(dummyImage, dummyData)], expectedSequential: true)
        ]

        for tc in table {
            let actual = ClipboardBatchPastePlan.shouldPasteSequentially(tc.contents)
            XCTAssertEqual(actual, tc.expectedSequential, "Failed case: \(tc.name)")
        }
    }

    func testOrderedPairsPreservesSelectionOrder() {
        let item1 = makeItem(preview: "First")
        let item2 = makeItem(preview: "Second")
        let item3 = makeItem(preview: "Third (no content)")

        let items = [item1, item2, item3]
        let pairs = ClipboardBatchPastePlan.orderedPairs(for: items) { item in
            if item.id == item3.id {
                return nil
            }
            return .text(item.preview)
        }

        XCTAssertEqual(pairs.count, 2)
        XCTAssertEqual(pairs[0].0.id, item1.id)
        XCTAssertEqual(pairs[1].0.id, item2.id)
    }
}
