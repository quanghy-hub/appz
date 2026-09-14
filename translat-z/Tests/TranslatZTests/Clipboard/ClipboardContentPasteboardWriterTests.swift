import AppKit
@testable import TranslatZ
import XCTest

final class ClipboardContentPasteboardWriterTests: XCTestCase {
    func testClipboardContentPasteboardWriterCombinesMultipleTextItems() {
        let pasteboard = NSPasteboard(name: NSPasteboard.Name(UUID().uuidString))

        let didWrite = ClipboardContentPasteboardWriter.write(
            [.text("First"), .text("Second")],
            to: pasteboard
        )

        XCTAssertTrue(didWrite)
        XCTAssertEqual(pasteboard.string(forType: .string), "First\n\nSecond")
    }

    func testClipboardContentPasteboardWriterWritesMultipleFileURLs() {
        let pasteboard = NSPasteboard(name: NSPasteboard.Name(UUID().uuidString))
        let first = URL(fileURLWithPath: "/tmp/first.txt")
        let second = URL(fileURLWithPath: "/tmp/second.txt")

        let didWrite = ClipboardContentPasteboardWriter.write(
            [
                .fileURL(first, isDirectory: false),
                .fileURL(second, isDirectory: false),
            ],
            to: pasteboard
        )

        let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: nil) as? [URL]
        XCTAssertTrue(didWrite)
        XCTAssertEqual(urls, [first, second])
    }

    func testClipboardContentPasteboardWriterRejectsMultipleImages() {
        let pasteboard = NSPasteboard(name: NSPasteboard.Name(UUID().uuidString))
        let first = TestHelpers.makeTestImage(width: 12, height: 8)
        let second = TestHelpers.makeTestImage(width: 10, height: 6)

        let didWrite = ClipboardContentPasteboardWriter.write(
            [
                .image(first, first.pngDataForTest),
                .image(second, second.pngDataForTest),
            ],
            to: pasteboard
        )

        XCTAssertFalse(didWrite)
        XCTAssertNil(pasteboard.data(forType: .png))
        XCTAssertNil(pasteboard.string(forType: .string))
    }

    func testClipboardContentPasteboardWriterWritesPNGAndTIFFForSingleImage() {
        let pasteboard = NSPasteboard(name: NSPasteboard.Name(UUID().uuidString))
        let image = TestHelpers.makeTestImage(width: 16, height: 16)
        let pngData = image.pngDataForTest

        ClipboardContentPasteboardWriter.write(
            .image(image, pngData),
            to: pasteboard
        )

        XCTAssertNotNil(pasteboard.data(forType: .png))
        XCTAssertNotNil(pasteboard.data(forType: .tiff))
        let readImages = pasteboard.readObjects(forClasses: [NSImage.self], options: nil) as? [NSImage]
        XCTAssertEqual(readImages?.count, 1)
    }

    func testClipboardContentPasteboardWriterCombinesMultipleTexts() {
        let contents: [ClipboardContent] = [
            .text("Line 1"),
            .text("Line 2"),
            .text("Line 3"),
        ]
        let pasteboard = NSPasteboard.withUniqueName()
        let success = ClipboardContentPasteboardWriter.write(contents, to: pasteboard)

        XCTAssertTrue(success)
        XCTAssertEqual(pasteboard.string(forType: .string), "Line 1\n\nLine 2\n\nLine 3")
    }
}
