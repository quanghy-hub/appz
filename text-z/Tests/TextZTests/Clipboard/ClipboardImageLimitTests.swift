import AppKit
import AppzClipboard
import XCTest

@MainActor
final class ClipboardImageLimitTests: XCTestCase {
    private func imagesDirectory(_ root: URL) -> URL {
        root.appendingPathComponent("Images", isDirectory: true)
    }

    private func imageFileNames(_ root: URL) -> [String] {
        (try? FileManager.default.contentsOfDirectory(atPath: imagesDirectory(root).path)) ?? []
    }

    func testOversizedImageIsRejectedWithoutWritingAFile() {
        let root = TestHelpers.temporaryDirectory()
        let store = ClipboardHistoryStore(
            limit: 10,
            storageDirectory: root,
            maximumImageBytes: 1024,
            maximumTotalImageBytes: 1_000_000
        )
        let oversized = Data(repeating: 0x11, count: 2048)

        store.add(.image(TestHelpers.makeTestImage(), oversized))
        store.waitForWriteToComplete()

        XCTAssertTrue(store.items.isEmpty, "An image above the per-image cap must not be added")
        XCTAssertTrue(imageFileNames(root).isEmpty, "An oversized image must not be written to disk")
    }

    func testByteCapEvictsOldestUnpinnedButNeverPinned() {
        let root = TestHelpers.temporaryDirectory()
        let store = ClipboardHistoryStore(
            limit: 10,
            storageDirectory: root,
            maximumImageBytes: 10000,
            maximumTotalImageBytes: 3000
        )
        let image = TestHelpers.makeTestImage()
        let pinnedData = Data(repeating: 0x01, count: 1500)
        let oldestUnpinnedData = Data(repeating: 0x02, count: 1500)
        let newestData = Data(repeating: 0x03, count: 1500)

        store.add(.image(image, pinnedData))
        store.waitForWriteToComplete()
        store.togglePin(store.items[0])
        store.waitForWriteToComplete()
        store.add(.image(image, oldestUnpinnedData))
        store.waitForWriteToComplete()
        store.add(.image(image, newestData))
        store.waitForWriteToComplete()

        let pinnedHash = ClipboardHistoryItemFactory.imageHash(pinnedData)
        let evictedHash = ClipboardHistoryItemFactory.imageHash(oldestUnpinnedData)
        let keptHash = ClipboardHistoryItemFactory.imageHash(newestData)

        XCTAssertEqual(store.items.count, 2, "Only unpinned entries should be evicted once the byte cap is exceeded")
        XCTAssertTrue(store.items.contains { $0.contentHash == pinnedHash && $0.isPinned }, "Pinned entry must survive")
        XCTAssertFalse(store.items.contains { $0.contentHash == evictedHash }, "Oldest unpinned image must be evicted")
        XCTAssertTrue(store.items.contains { $0.contentHash == keptHash }, "Newest image must survive")
    }

    func testOrphanSweepOnSaveRemovesFilesOfRemovedEntries() throws {
        let root = TestHelpers.temporaryDirectory()
        let store = ClipboardHistoryStore(limit: 10, storageDirectory: root)
        let images = imagesDirectory(root)

        let image = TestHelpers.makeTestImage()
        let data = try XCTUnwrap(image.pngDataForTest)
        store.add(.image(image, data))
        store.waitForWriteToComplete()
        let fileName = try XCTUnwrap(store.items.first?.imageFileName)
        let storedURL = images.appendingPathComponent(fileName)
        XCTAssertTrue(FileManager.default.fileExists(atPath: storedURL.path))

        try store.delete(XCTUnwrap(store.items.first))
        store.waitForWriteToComplete()
        XCTAssertFalse(FileManager.default.fileExists(atPath: storedURL.path), "Delete must remove the image file")

        // Simulate a file left behind by an entry that was removed from the manifest (e.g. a crash mid-delete).
        let orphanURL = images.appendingPathComponent("orphan-\(UUID().uuidString).png")
        try Data([1, 2, 3]).write(to: orphanURL)
        store.add(.text("trigger save and sweep"))
        store.waitForWriteToComplete()

        XCTAssertFalse(
            FileManager.default.fileExists(atPath: orphanURL.path),
            "Save must sweep image files that no manifest entry references"
        )
    }
}
