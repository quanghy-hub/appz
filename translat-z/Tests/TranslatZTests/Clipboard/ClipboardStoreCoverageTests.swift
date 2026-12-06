import AppKit
import AppzClipboard
import XCTest

@MainActor
final class ClipboardStoreCoverageTests: XCTestCase {
    func testPersistenceIssueMessages() {
        let issues: [ClipboardHistoryPersistenceIssue] = [
            .storageDirectoryUnavailable("disk full"),
            .manifestUnreadable("permission denied"),
            .manifestCorrupt("bad json"),
            .manifestWriteFailed("readonly"),
            .imageCleanupFailed("file locked")
        ]

        for issue in issues {
            XCTAssertFalse(issue.message.isEmpty)
        }
    }

    func testImageSupportEdgeCases() {
        // Invalid URL returns nil
        let nonExistentURL = URL(fileURLWithPath: "/nonexistent/path/image.png")
        XCTAssertNil(ClipboardImageThumbnailLoader.thumbnail(at: nonExistentURL, maxPixelSize: 32))

        // Image with no representations falls back to size
        let emptyImage = NSImage(size: NSSize(width: 40, height: 30))
        XCTAssertEqual(emptyImage.clipboardPixelSize, CGSize(width: 40, height: 30))
    }

    func testClipboardManagerMethods() {
        let pasteboard = NSPasteboard(name: NSPasteboard.Name(UUID().uuidString))
        let manager = ClipboardManager(pasteboard: pasteboard)

        // Monitoring start/stop
        manager.startMonitoring()
        XCTAssertTrue(manager.isMonitoring)
        manager.stopMonitoring()
        XCTAssertFalse(manager.isMonitoring)

        // writeToClipboard string
        manager.writeToClipboard("Hello text")
        XCTAssertEqual(pasteboard.string(forType: .string), "Hello text")

        // writeToClipboard single content
        manager.writeToClipboard(.text("Single item"))
        XCTAssertEqual(pasteboard.string(forType: .string), "Single item")

        // writeToClipboard array of content
        manager.writeToClipboard([.text("Item 1"), .text("Item 2")])
        XCTAssertEqual(pasteboard.string(forType: .string), "Item 1\n\nItem 2")

        // Reading file and folder URLs
        let tempDir = TestHelpers.temporaryDirectory()
        let fileURL = tempDir.appendingPathComponent("test.txt")
        try? "content".write(to: fileURL, atomically: true, encoding: .utf8)

        pasteboard.clearContents()
        pasteboard.setString(fileURL.absoluteString, forType: .fileURL)
        manager.checkPasteboard()

        var received: ClipboardContent?
        manager.onNewItem = { received = $0 }
        manager.checkPasteboard()

        // Test with folder
        pasteboard.clearContents()
        pasteboard.setString(tempDir.absoluteString, forType: .fileURL)
        manager.checkPasteboard()
        if case let .fileURL(url, isDir)? = received {
            XCTAssertEqual(url.path, tempDir.path)
            XCTAssertTrue(isDir)
        }
    }

    func testStoreDeleteAndUpdateLimit() {
        let storageDir = TestHelpers.temporaryDirectory()
        let store = ClipboardHistoryStore(limit: 5, storageDirectory: storageDir)

        store.add(.text("Item 1"))
        store.add(.text("Item 2"))
        store.add(.text("Item 3"))

        XCTAssertEqual(store.items.count, 3)

        // Delete an item
        let itemToDelete = store.items[1]
        store.delete(itemToDelete)
        XCTAssertEqual(store.items.count, 2)
        XCTAssertFalse(store.items.contains { $0.id == itemToDelete.id })

        // Update limit
        store.updateLimit(1)
        store.waitForWriteToComplete()
        XCTAssertEqual(store.items.count, 1)
    }

    func testStoreUndoClear() {
        let storageDir = TestHelpers.temporaryDirectory()
        let store = ClipboardHistoryStore(limit: 10, storageDirectory: storageDir)

        store.add(.text("Keep me"))
        store.togglePin(store.items[0])
        store.add(.text("Remove me"))

        XCTAssertEqual(store.items.count, 2)

        store.clearUnpinned()
        XCTAssertEqual(store.items.count, 1)
        XCTAssertTrue(store.canUndoClear)

        store.undoClear()
        XCTAssertEqual(store.items.count, 2)
        XCTAssertFalse(store.canUndoClear)
        XCTAssertTrue(store.items.contains { $0.text == "Remove me" })
    }

    func testStoreContentAndCopy() {
        let storageDir = TestHelpers.temporaryDirectory()
        let store = ClipboardHistoryStore(limit: 10, storageDirectory: storageDir)

        // Text content
        store.add(.text("Copyable text"))
        let textItem = store.items[0]
        if case let .text(t)? = store.content(for: textItem) {
            XCTAssertEqual(t, "Copyable text")
        } else {
            XCTFail("Expected text content")
        }

        // Copy text
        let pb = NSPasteboard(name: NSPasteboard.Name(UUID().uuidString))
        let mgr = ClipboardManager(pasteboard: pb)
        store.copy(textItem, using: mgr)
        XCTAssertEqual(pb.string(forType: .string), "Copyable text")

        // Copy without manager (default writer)
        store.copy(textItem)

        // File content
        let tempDir = TestHelpers.temporaryDirectory()
        let fileURL = tempDir.appendingPathComponent("sample.txt")
        try? "abc".write(to: fileURL, atomically: true, encoding: .utf8)
        store.add(.fileURL(fileURL, isDirectory: false))
        store.waitForWriteToComplete()
        let fileItem = store.items[0]
        if case let .fileURL(url, isDir)? = store.content(for: fileItem) {
            XCTAssertEqual(url.path, fileURL.path)
            XCTAssertFalse(isDir)
        } else {
            XCTFail("Expected fileURL content")
        }

        // Image content
        let img = TestHelpers.makeTestImage(width: 8, height: 8)
        store.add(.image(img, img.pngDataForTest))
        store.waitForWriteToComplete()
        let imgItem = store.items[0]
        if case let .image(loadedImg, _)? = store.content(for: imgItem) {
            XCTAssertEqual(loadedImg.size, img.size)
        } else {
            XCTFail("Expected image content")
        }
    }

    func testDiskStoreDirectHelpers() throws {
        let storageDir = TestHelpers.temporaryDirectory()
        let diskStore = ClipboardHistoryDiskStore(storageDirectory: storageDir)

        // Test display name
        let path = "/tmp"
        XCTAssertFalse(diskStore.displayName(atPath: path).isEmpty)

        // Default storage directory init with custom fileManager to keep hermetic
        let customFM = FileManager()
        let defaultStore = ClipboardHistoryDiskStore(fileManager: customFM)
        XCTAssertNotNil(defaultStore)

        // removeImageFile for existing file
        let image = TestHelpers.makeTestImage(width: 8, height: 8)
        let fileName = "removable.png"
        try? diskStore.writeImageData(try XCTUnwrap(image.pngDataForTest), fileName: fileName)
        XCTAssertTrue(diskStore.imageExists(fileName: fileName))
        let issue = diskStore.removeImageFile(fileName: fileName)
        XCTAssertNil(issue)
        XCTAssertFalse(diskStore.imageExists(fileName: fileName))
    }

    func testClipboardPNGData() {
        let image = TestHelpers.makeTestImage(width: 10, height: 10)
        XCTAssertNotNil(image.clipboardPNGData)
    }

    func testStoreDeleteImageItemRemovesFile() async {
        let storageDir = TestHelpers.temporaryDirectory()
        let store = ClipboardHistoryStore(limit: 5, storageDirectory: storageDir)
        let img = TestHelpers.makeTestImage(width: 8, height: 8)
        store.add(.image(img, img.pngDataForTest))
        store.waitForWriteToComplete()
        XCTAssertEqual(store.items.count, 1)
        let imageItem = store.items[0]
        guard let fileName = imageItem.imageFileName else {
            XCTFail("Missing imageFileName")
            return
        }
        let filePath = storageDir.appendingPathComponent("Images/\(fileName)").path
        XCTAssertTrue(FileManager.default.fileExists(atPath: filePath))

        store.delete(imageItem)
        store.waitForWriteToComplete()
        // waitForWriteToComplete drains ioQueue, but afterSuccessfulWrite is dispatched
        // to @MainActor via Task{}; poll until the file is gone.
        let fileGone = await TestHelpers.eventually { !FileManager.default.fileExists(atPath: filePath) }
        XCTAssertTrue(fileGone, "Image file should be removed after delete")
        XCTAssertEqual(store.items.count, 0)
        XCTAssertFalse(FileManager.default.fileExists(atPath: filePath))
    }

    func testStoreLoadThumbnailAsyncWrapper() async {
        let storageDir = TestHelpers.temporaryDirectory()
        let store = ClipboardHistoryStore(limit: 5, storageDirectory: storageDir)
        let img = TestHelpers.makeTestImage(width: 16, height: 16)
        store.add(.image(img, img.pngDataForTest))
        store.waitForWriteToComplete()

        let thumb = await store.loadThumbnail(for: store.items[0], maxPixelSize: 32)
        XCTAssertNotNil(thumb)
    }

    func testDiskStoreImageDataMissingReturnsNil() {
        let storageDir = TestHelpers.temporaryDirectory()
        let diskStore = ClipboardHistoryDiskStore(storageDirectory: storageDir)
        XCTAssertNil(diskStore.imageData(for: "doesnotexist.png"))
        XCTAssertNil(diskStore.image(for: "doesnotexist.png"))
        XCTAssertNil(diskStore.thumbnail(for: "doesnotexist.png", maxPixelSize: 32))
    }

    func testDiskStoreWriteImageDataAsyncFailsGracefully() {
        let storageDir = TestHelpers.temporaryDirectory()
        // Create a regular file where the Images directory should be so createDirectories fails
        let blockerFile = storageDir.appendingPathComponent("Images")
        try? "not a directory".write(to: blockerFile, atomically: true, encoding: .utf8)

        let diskStore = ClipboardHistoryDiskStore(storageDirectory: storageDir)
        let exp = expectation(description: "completion called with issue")
        diskStore.writeImageDataAsync(Data([1, 2, 3]), fileName: "test.png") { issue in
            XCTAssertNotNil(issue)
            exp.fulfill()
        }
        wait(for: [exp], timeout: 1.0)
    }

    func testDiskStoreWriteManifestFailsGracefully() {
        let storageDir = TestHelpers.temporaryDirectory()
        // Create a directory where manifest.json file should be so writing to it fails
        let blockerDir = storageDir.appendingPathComponent("manifest.json")
        try? FileManager.default.createDirectory(at: blockerDir, withIntermediateDirectories: true)

        let diskStore = ClipboardHistoryDiskStore(storageDirectory: storageDir)
        let exp = expectation(description: "manifest write failure")
        _ = diskStore.writeManifest(items: []) { issue in
            XCTAssertNotNil(issue)
            exp.fulfill()
        }
        wait(for: [exp], timeout: 1.0)
    }

    func testDiskStoreRemoveNonexistentImageFile() {
        let storageDir = TestHelpers.temporaryDirectory()
        let diskStore = ClipboardHistoryDiskStore(storageDirectory: storageDir)
        let issue = diskStore.removeImageFile(fileName: "nonexistent.png")
        XCTAssertNil(issue)
    }

    func testStoreEnforceLimitDeletesImageFiles() async {
        let storageDir = TestHelpers.temporaryDirectory()
        let store = ClipboardHistoryStore(limit: 1, storageDirectory: storageDir)
        let img = TestHelpers.makeTestImage(width: 8, height: 8)
        store.add(.image(img, img.pngDataForTest))
        store.waitForWriteToComplete()
        guard let firstFileName = store.items.first?.imageFileName else {
            XCTFail("Missing first image file name")
            return
        }

        // Add second item, which pushes out the first item
        store.add(.text("Second item"))
        store.waitForWriteToComplete()
        // afterSuccessfulWrite runs on @MainActor via Task{}; poll until the file is gone.
        let imagePath = storageDir.appendingPathComponent("Images/\(firstFileName)").path
        let evicted = await TestHelpers.eventually { !FileManager.default.fileExists(atPath: imagePath) }
        XCTAssertTrue(evicted, "Evicted image file should be removed after limit enforcement")
        XCTAssertEqual(store.items.count, 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: imagePath))
    }
}
