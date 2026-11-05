import AppKit
@testable import TranslatZ
import XCTest

final class ClipboardMixedContentWriterTests: XCTestCase {
    func testMixingTextAndImageWritesBothRepresentations() throws {
        let pasteboard = NSPasteboard(name: NSPasteboard.Name(UUID().uuidString))
        let image = TestHelpers.makeTestImage(width: 16, height: 16)
        let pngData = try XCTUnwrap(image.pngDataForTest)

        let didWrite = ClipboardContentPasteboardWriter.write(
            [.text("Sample caption"), .image(image, pngData)],
            to: pasteboard
        )

        XCTAssertTrue(didWrite, "Writing text and image should succeed")
        XCTAssertEqual(pasteboard.string(forType: .string), "Sample caption")
        XCTAssertNotNil(pasteboard.data(forType: .png))
        XCTAssertNotNil(pasteboard.data(forType: .tiff))
    }

    func testEmptyContentReturnsFalse() {
        let pasteboard = NSPasteboard(name: NSPasteboard.Name(UUID().uuidString))
        let didWrite = ClipboardContentPasteboardWriter.write([], to: pasteboard)
        XCTAssertFalse(didWrite)
    }

    func testMixingTextAndFileURLWritesBothRepresentations() {
        let pasteboard = NSPasteboard(name: NSPasteboard.Name(UUID().uuidString))
        let fileURL = URL(fileURLWithPath: "/tmp/testfile.txt")

        let didWrite = ClipboardContentPasteboardWriter.write(
            [.text("Some text"), .fileURL(fileURL, isDirectory: false)],
            to: pasteboard
        )

        XCTAssertTrue(didWrite)
        XCTAssertEqual(pasteboard.string(forType: .string), "Some text")
        XCTAssertNotNil(pasteboard.string(forType: .fileURL))
    }

    func testMixingImageAndFileURLWritesBothRepresentations() throws {
        let pasteboard = NSPasteboard(name: NSPasteboard.Name(UUID().uuidString))
        let image = TestHelpers.makeTestImage(width: 12, height: 12)
        let pngData = try XCTUnwrap(image.pngDataForTest)
        let fileURL = URL(fileURLWithPath: "/tmp/photo.jpg")

        let didWrite = ClipboardContentPasteboardWriter.write(
            [.image(image, pngData), .fileURL(fileURL, isDirectory: false)],
            to: pasteboard
        )

        XCTAssertTrue(didWrite)
        XCTAssertNotNil(pasteboard.data(forType: .png))
        XCTAssertNotNil(pasteboard.string(forType: .fileURL))
    }

    func testMixingTextAndImageAndFileURLWritesAllRepresentations() throws {
        let pasteboard = NSPasteboard(name: NSPasteboard.Name(UUID().uuidString))
        let image = TestHelpers.makeTestImage(width: 20, height: 20)
        let pngData = try XCTUnwrap(image.pngDataForTest)
        let fileURL = URL(fileURLWithPath: "/tmp/doc.pdf")

        let didWrite = ClipboardContentPasteboardWriter.write(
            [.text("Document notes"), .image(image, pngData), .fileURL(fileURL, isDirectory: false)],
            to: pasteboard
        )

        XCTAssertTrue(didWrite)
        XCTAssertEqual(pasteboard.string(forType: .string), "Document notes")
        XCTAssertNotNil(pasteboard.data(forType: .png))
        XCTAssertNotNil(pasteboard.string(forType: .fileURL))
    }
}
