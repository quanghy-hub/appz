import AppKit
import AppzClipboard
import XCTest

final class ClipboardHistoryStoreTests: XCTestCase {
    @MainActor
    func testClipboardHistoryStoresTextAndRejectsConsecutiveDuplicate() {
        let store = ClipboardHistoryStore(limit: 100, storageDirectory: TestHelpers.temporaryDirectory())

        store.add(.text("Hello clipboard"))
        store.add(.text("Hello clipboard"))

        XCTAssertEqual(store.items.count, 1)
        XCTAssertEqual(store.items.first?.kind, .text)
        XCTAssertEqual(store.items.first?.text, "Hello clipboard")
    }

    @MainActor
    func testClipboardHistoryStoresOCROrigin() {
        let store = ClipboardHistoryStore(limit: 100, storageDirectory: TestHelpers.temporaryDirectory())

        store.addOCRText("Text from screenshot")
        store.add(.text("Clipboard text"))

        XCTAssertTrue(store.items.contains { $0.text == "Text from screenshot" && $0.origin == .ocr && $0.isOCRText })
        XCTAssertTrue(store.items.contains { $0.text == "Clipboard text" && $0.origin == .clipboard })
    }

    @MainActor
    func testClipboardHistoryStoresFileAndFolderPathsOnly() {
        let directory = TestHelpers.temporaryDirectory()
        let fileURL = directory.appendingPathComponent("note.txt")
        try? "hello".write(to: fileURL, atomically: true, encoding: .utf8)

        let storeDirectory = TestHelpers.temporaryDirectory()
        let store = ClipboardHistoryStore(limit: 100, storageDirectory: storeDirectory)
        store.add(.fileURL(fileURL, isDirectory: false))
        store.add(.fileURL(directory, isDirectory: true))
        store.waitForWriteToComplete()

        XCTAssertTrue(store.items.contains { $0.kind == .file && $0.filePath == fileURL.path && $0.imageFileName == nil })
        XCTAssertTrue(store.items.contains { $0.kind == .folder && $0.filePath == directory.path && $0.imageFileName == nil })

        let reloadedStore = ClipboardHistoryStore(limit: 100, storageDirectory: storeDirectory)
        XCTAssertTrue(reloadedStore.items.contains { $0.kind == .file && $0.filePath == fileURL.path })
        XCTAssertTrue(reloadedStore.items.contains { $0.kind == .folder && $0.filePath == directory.path })
    }

    @MainActor
    func testClipboardHistoryStoresImage() {
        let store = ClipboardHistoryStore(limit: 100, storageDirectory: TestHelpers.temporaryDirectory())
        let image = TestHelpers.makeTestImage()

        store.add(.image(image, image.pngDataForTest))

        XCTAssertEqual(store.items.count, 1)
        XCTAssertEqual(store.items.first?.kind, .image)
        XCTAssertNotNil(store.image(for: store.items[0]))
        XCTAssertNotNil(store.thumbnail(for: store.items[0]))
    }

    @MainActor
    func testClipboardHistoryPinAndClearUnpinned() {
        let store = ClipboardHistoryStore(limit: 100, storageDirectory: TestHelpers.temporaryDirectory())

        store.add(.text("First"))
        store.add(.text("Second"))
        let pinned = store.items[1]
        store.togglePin(pinned)
        store.clearUnpinned()

        XCTAssertEqual(store.items.count, 1)
        XCTAssertEqual(store.items.first?.text, "First")
        XCTAssertTrue(store.items.first?.isPinned ?? false)
    }

    @MainActor
    func testClipboardHistoryPersistsManifestAndImages() {
        let directory = TestHelpers.temporaryDirectory()
        let firstStore = ClipboardHistoryStore(limit: 100, storageDirectory: directory)
        let image = TestHelpers.makeTestImage()

        firstStore.add(.text("Persist me"))
        firstStore.addOCRText("Persist OCR")
        firstStore.add(.image(image, image.pngDataForTest))
        firstStore.waitForWriteToComplete()

        let secondStore = ClipboardHistoryStore(limit: 100, storageDirectory: directory)

        XCTAssertEqual(secondStore.items.count, 3)
        XCTAssertTrue(secondStore.items.contains { $0.text == "Persist me" })
        XCTAssertTrue(secondStore.items.contains { $0.text == "Persist OCR" && $0.origin == .ocr })
        XCTAssertNotNil(secondStore.items.first(where: { $0.kind == .image }).flatMap(secondStore.image))
    }

    @MainActor
    func testClipboardHistoryBacksUpCorruptManifest() {
        let directory = TestHelpers.temporaryDirectory()
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let manifestURL = directory.appendingPathComponent("manifest.json")
        try? "{ invalid json".write(to: manifestURL, atomically: true, encoding: .utf8)

        let store = ClipboardHistoryStore(limit: 100, storageDirectory: directory)
        store.waitForWriteToComplete()
        let files = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []

        XCTAssertTrue(store.items.isEmpty)
        XCTAssertTrue(files.contains { $0.hasPrefix("manifest.corrupt-") && $0.hasSuffix(".json") })
        XCTAssertEqual(store.persistenceIssue?.message.contains("corrupt"), true)
    }

    @MainActor
    func testClipboardHistoryLimitRemovesOldestUnpinnedOnly() {
        let store = ClipboardHistoryStore(limit: 2, storageDirectory: TestHelpers.temporaryDirectory())

        store.add(.text("Keep pinned"))
        store.togglePin(store.items[0])
        store.add(.text("Old"))
        store.add(.text("Newer"))
        store.add(.text("Newest"))

        XCTAssertEqual(store.items.count, 3)
        XCTAssertTrue(store.items.contains { $0.text == "Keep pinned" && $0.isPinned })
        XCTAssertFalse(store.items.contains { $0.text == "Old" })
        XCTAssertTrue(store.items.contains { $0.text == "Newer" })
        XCTAssertTrue(store.items.contains { $0.text == "Newest" })
    }

    @MainActor
    func testClipboardHistoryDiskStoreCreatesDirectoryWhenWritingImageData() throws {
        let dir = TestHelpers.temporaryDirectory().appendingPathComponent("SubDir/ClipboardHistory", isDirectory: true)
        let diskStore = ClipboardHistoryDiskStore(storageDirectory: dir)

        let image = TestHelpers.makeTestImage(width: 8, height: 8)
        guard let data = image.pngDataForTest else {
            XCTFail("Failed to generate test image data")
            return
        }

        XCTAssertNoThrow(try diskStore.writeImageData(data, fileName: "test.png"))
        XCTAssertTrue(diskStore.imageExists(fileName: "test.png"))
    }

    @MainActor
    func testClipboardHistoryPreservesIndentationWhitespace() {
        let store = ClipboardHistoryStore(limit: 100, storageDirectory: TestHelpers.temporaryDirectory())
        let indentedCode = "    func hello() {\n        print(\"World\")\n    }"
        store.add(.text(indentedCode))

        XCTAssertEqual(store.items.count, 1)
        XCTAssertEqual(store.items.first?.text, indentedCode)
    }
}
