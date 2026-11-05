import AppKit
@testable import TranslatZ
import XCTest

@MainActor
final class ClipboardImageFailureTests: XCTestCase {
    // MARK: - Point 1: writeImageDataAsync failure handling

    func testAsyncImageWriteFailureWithUnwritableDirectoryRemovesItemAndSavesManifest() async throws {
        let storageDir = TestHelpers.temporaryDirectory()
        let store = ClipboardHistoryStore(limit: 10, storageDirectory: storageDir)

        // Seed with a text item
        store.add(.text("Existing text item"))
        store.waitForWriteToComplete()
        await Task.yield()

        // Make Images directory immutable so image file write fails
        let imagesDir = storageDir.appendingPathComponent("Images")
        try FileManager.default.setAttributes([.immutable: true], ofItemAtPath: imagesDir.path)
        defer {
            try? FileManager.default.setAttributes([.immutable: false], ofItemAtPath: imagesDir.path)
        }

        let image = TestHelpers.makeTestImage(width: 16, height: 16)
        let data = try XCTUnwrap(image.pngDataForTest)

        // Add image: initially inserted, then async write fails
        store.add(.image(image, data))

        // Wait for IO queue and main actor tasks
        store.waitForWriteToComplete()
        await Task.yield()
        store.waitForWriteToComplete()
        await Task.yield()

        // Item should have been removed from store.items
        XCTAssertFalse(
            store.items.contains(where: { $0.kind == .image }),
            "Failed image item must be removed from items on write failure"
        )
        XCTAssertEqual(store.items.count, 1)
        XCTAssertEqual(store.items.first?.text, "Existing text item")
        XCTAssertNotNil(store.persistenceIssue, "persistenceIssue must be set on write failure")

        // Manifest on disk must not contain the failed image item
        let manifestData = try Data(contentsOf: storageDir.appendingPathComponent("manifest.json"))
        let reloadedItems = try JSONDecoder.clipboardHistory.decode([ClipboardHistoryItem].self, from: manifestData)
        XCTAssertFalse(
            reloadedItems.contains(where: { $0.kind == .image }),
            "Manifest on disk must have the failed image removed"
        )
    }

    func testAsyncImageWriteFailureWithSimulatedErrorRemovesItemAndSavesManifest() async throws {
        let storageDir = TestHelpers.temporaryDirectory()
        let store = ClipboardHistoryStore(limit: 10, storageDirectory: storageDir)

        store.add(.text("Keep me"))
        store.waitForWriteToComplete()
        await Task.yield()

        // Enable simulated write failure
        store.simulateImageWriteFailureForTesting = true

        let image = TestHelpers.makeTestImage(width: 20, height: 20)
        let data = try XCTUnwrap(image.pngDataForTest)

        store.add(.image(image, data))

        // Wait for failure callback on MainActor
        store.waitForWriteToComplete()
        await Task.yield()
        store.waitForWriteToComplete()
        await Task.yield()

        XCTAssertFalse(store.items.contains(where: { $0.kind == .image }))
        XCTAssertEqual(store.items.count, 1)
        XCTAssertEqual(store.items.first?.text, "Keep me")
        XCTAssertNotNil(store.persistenceIssue)

        let manifestData = try Data(contentsOf: storageDir.appendingPathComponent("manifest.json"))
        let manifestItems = try JSONDecoder.clipboardHistory.decode([ClipboardHistoryItem].self, from: manifestData)
        XCTAssertEqual(manifestItems.count, 1)
        XCTAssertEqual(manifestItems.first?.text, "Keep me")
    }

    func testAsyncImageWriteFailureWithUnavailableStorageDirectory() async throws {
        let invalidDir = URL(fileURLWithPath: "/dev/null/impossible/store")
        let store = ClipboardHistoryStore(limit: 10, storageDirectory: invalidDir)

        let image = TestHelpers.makeTestImage(width: 16, height: 16)
        let data = try XCTUnwrap(image.pngDataForTest)

        store.add(.image(image, data))
        store.waitForWriteToComplete()
        await Task.yield()

        XCTAssertFalse(store.items.contains(where: { $0.kind == .image }))
        XCTAssertNotNil(store.persistenceIssue)
    }

    // MARK: - Point 2: load() drops missing images, keeps other items, saves manifest

    func testLoadManifestDropsMissingImageItemAndKeepsOtherItems() throws {
        let tempDir = TestHelpers.temporaryDirectory()
        let imagesDir = tempDir.appendingPathComponent("Images", isDirectory: true)
        try FileManager.default.createDirectory(at: imagesDir, withIntermediateDirectories: true)

        // Write an existing image file
        let existingFileName = "existing-image.png"
        let testImage = TestHelpers.makeTestImage(width: 24, height: 24)
        let testImageData = try XCTUnwrap(testImage.pngDataForTest)
        try testImageData.write(to: imagesDir.appendingPathComponent(existingFileName))

        // Create fixture items:
        // 1. Text item (keep)
        // 2. Existing image item (keep)
        // 3. Missing image item (drop)
        // 4. File item (keep)
        let textItem = ClipboardHistoryItem(
            kind: .text,
            origin: .clipboard,
            preview: "Fixture Text",
            text: "Fixture Text",
            contentHash: "hash-text"
        )
        let existingImageItem = ClipboardHistoryItem(
            kind: .image,
            preview: "Existing Image",
            imageFileName: existingFileName,
            imageWidth: 24,
            imageHeight: 24,
            contentHash: "hash-existing-img"
        )
        let missingImageItem = ClipboardHistoryItem(
            kind: .image,
            preview: "Missing Image",
            imageFileName: "non-existent-image-\(UUID().uuidString).png",
            imageWidth: 32,
            imageHeight: 32,
            contentHash: "hash-missing-img"
        )
        let fileItem = ClipboardHistoryItem(
            kind: .file,
            preview: "note.txt",
            filePath: "/tmp/note.txt",
            contentHash: "hash-file"
        )

        let fixtureItems = [textItem, existingImageItem, missingImageItem, fileItem]
        let manifestData = try JSONEncoder.clipboardHistory.encode(fixtureItems)
        try manifestData.write(to: tempDir.appendingPathComponent("manifest.json"), options: .atomic)

        // Initialize store which loads manifest fixture
        let store = ClipboardHistoryStore(limit: 100, storageDirectory: tempDir)
        store.waitForWriteToComplete()

        // Verify loaded items
        XCTAssertEqual(store.items.count, 3, "Missing image item must be dropped, 3 items remain")
        XCTAssertTrue(store.items.contains(where: { $0.id == textItem.id }), "Text item kept")
        XCTAssertTrue(store.items.contains(where: { $0.id == existingImageItem.id }), "Existing image kept")
        XCTAssertTrue(store.items.contains(where: { $0.id == fileItem.id }), "File item kept")
        XCTAssertFalse(store.items.contains(where: { $0.id == missingImageItem.id }), "Missing image dropped")

        // Verify that manifest on disk was updated to remove the dropped missing image item
        let updatedManifestData = try Data(contentsOf: tempDir.appendingPathComponent("manifest.json"))
        let savedItems = try JSONDecoder.clipboardHistory.decode([ClipboardHistoryItem].self, from: updatedManifestData)
        XCTAssertEqual(savedItems.count, 3)
        XCTAssertFalse(savedItems.contains(where: { $0.id == missingImageItem.id }))
    }

    func testLoadManifestDropsImageItemWithNilImageFileName() throws {
        let tempDir = TestHelpers.temporaryDirectory()
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)

        let textItem = ClipboardHistoryItem(
            kind: .text,
            preview: "Text",
            text: "Text",
            contentHash: "hash-text"
        )
        let corruptImageItem = ClipboardHistoryItem(
            kind: .image,
            preview: "Image without filename",
            imageFileName: nil,
            contentHash: "hash-no-filename"
        )

        let manifestData = try JSONEncoder.clipboardHistory.encode([textItem, corruptImageItem])
        try manifestData.write(to: tempDir.appendingPathComponent("manifest.json"), options: .atomic)

        let store = ClipboardHistoryStore(limit: 10, storageDirectory: tempDir)
        store.waitForWriteToComplete()

        XCTAssertEqual(store.items.count, 1)
        XCTAssertEqual(store.items.first?.id, textItem.id)
    }

    // MARK: - Point 3: pendingImageData fallback while write is in flight

    func testInFlightImageReturnsDataFromPendingImageDataFallback() throws {
        let storageDir = TestHelpers.temporaryDirectory()
        let store = ClipboardHistoryStore(limit: 10, storageDirectory: storageDir)

        let testImage = TestHelpers.makeTestImage(width: 30, height: 30)
        let data = try XCTUnwrap(testImage.pngDataForTest)

        // Suspend the IO queue so the async write cannot complete yet
        store.suspendIOQueueForTesting()

        store.add(.image(testImage, data))

        guard let item = store.items.first, let fileName = item.imageFileName else {
            store.resumeIOQueueForTesting()
            XCTFail("Missing item or imageFileName")
            return
        }

        // Verify file is NOT on disk yet
        let imagePath = storageDir.appendingPathComponent("Images/\(fileName)").path
        XCTAssertFalse(
            FileManager.default.fileExists(atPath: imagePath),
            "Image file must not yet exist on disk while write is suspended/in flight"
        )

        // Read while in-flight: store.image(for:) must return the image via pendingImageData
        let inFlightImage = store.image(for: item)
        XCTAssertNotNil(inFlightImage, "image(for:) must return image from pending data while write in flight")

        // thumbnail(for:) and content(for:) must also work from pending data
        let inFlightThumb = store.thumbnail(for: item, maxPixelSize: 32)
        XCTAssertNotNil(inFlightThumb, "thumbnail(for:) must return image from pending data while write in flight")

        let inFlightContent = store.content(for: item)
        if case let .image(retrievedImage, retrievedData)? = inFlightContent {
            XCTAssertNotNil(retrievedImage)
            XCTAssertEqual(retrievedData, data)
        } else {
            XCTFail("Expected .image content from in-flight item")
        }

        // Resume IO queue and wait for completion
        store.resumeIOQueueForTesting()
        store.waitForWriteToComplete()

        // Now file must exist on disk
        XCTAssertTrue(
            FileManager.default.fileExists(atPath: imagePath),
            "Image file must exist on disk after write completes"
        )

        // And reading still returns image
        let completedImage = store.image(for: item)
        XCTAssertNotNil(completedImage)
    }

    // MARK: - Edge cases & coverage

    func testClipboardHistoryDiskStoreDefaultInitializer() {
        let diskStore = ClipboardHistoryDiskStore()
        XCTAssertNotNil(diskStore)
    }

    func testLoadThumbnailAsyncDelegatesToThumbnail() async {
        let storageDir = TestHelpers.temporaryDirectory()
        let store = ClipboardHistoryStore(limit: 10, storageDirectory: storageDir)
        let testImage = TestHelpers.makeTestImage(width: 20, height: 20)
        store.add(.image(testImage, testImage.pngDataForTest))
        store.waitForWriteToComplete()

        let item = store.items[0]
        let thumb = await store.loadThumbnail(for: item, maxPixelSize: 16)
        XCTAssertNotNil(thumb)
    }

    func testSimulateImageWriteFailureGetterAndEvictionOfImagesOnLimitUpdate() {
        let storageDir = TestHelpers.temporaryDirectory()
        let store = ClipboardHistoryStore(limit: 2, storageDirectory: storageDir)

        store.simulateImageWriteFailureForTesting = true
        XCTAssertTrue(store.simulateImageWriteFailureForTesting)
        store.simulateImageWriteFailureForTesting = false
        XCTAssertFalse(store.simulateImageWriteFailureForTesting)

        let img1 = TestHelpers.makeTestImage(width: 10, height: 10)
        let img2 = TestHelpers.makeTestImage(width: 12, height: 12)
        store.add(.image(img1, img1.pngDataForTest))
        store.add(.image(img2, img2.pngDataForTest))
        store.waitForWriteToComplete()

        // Lower limit to 1 so an image is evicted and its file removed
        store.updateLimit(1)
        store.waitForWriteToComplete()

        XCTAssertEqual(store.items.count, 1)
    }
}
