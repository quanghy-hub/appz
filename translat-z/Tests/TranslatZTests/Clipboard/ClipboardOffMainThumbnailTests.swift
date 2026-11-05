import AppKit
@testable import TranslatZ
import XCTest

@MainActor
final class ClipboardOffMainThumbnailTests: XCTestCase {
    func testAddImageAppearsImmediatelyAndWritesOffMain() throws {
        let storageDir = TestHelpers.temporaryDirectory()
        let store = ClipboardHistoryStore(limit: 10, storageDirectory: storageDir)
        let image = TestHelpers.makeTestImage(width: 32, height: 32)
        let data = try XCTUnwrap(image.pngDataForTest)

        store.add(.image(image, data))

        // Item appears immediately in store.items
        XCTAssertEqual(store.items.count, 1)
        XCTAssertEqual(store.items[0].kind, .image)
        guard let fileName = store.items[0].imageFileName else {
            XCTFail("Missing imageFileName")
            return
        }

        // Wait for background write to complete
        store.waitForWriteToComplete()

        let imagePath = storageDir.appendingPathComponent("Images/\(fileName)").path
        XCTAssertTrue(FileManager.default.fileExists(atPath: imagePath))
    }

    func testAsyncThumbnailDecodesAndPopulatesCache() async {
        let storageDir = TestHelpers.temporaryDirectory()
        let store = ClipboardHistoryStore(limit: 10, storageDirectory: storageDir)
        let testImage = TestHelpers.makeTestImage(width: 64, height: 64)
        store.add(.image(testImage, testImage.pngDataForTest))
        store.waitForWriteToComplete()

        let item = store.items[0]

        // Async thumbnail decodes off main actor
        let asyncThumb = await store.thumbnail(for: item, maxPixelSize: 32)
        XCTAssertNotNil(asyncThumb)

        // Sync cached thumbnail returns the cached image fast
        let cachedThumb = store.cachedThumbnail(for: item, maxPixelSize: 32)
        XCTAssertNotNil(cachedThumb)
        XCTAssertTrue(asyncThumb === cachedThumb, "Cached thumbnail should return the exact cached instance from NSCache")
    }

    func testSyncThumbnailCachesDecodedResult() {
        let storageDir = TestHelpers.temporaryDirectory()
        let store = ClipboardHistoryStore(limit: 10, storageDirectory: storageDir)
        let testImage = TestHelpers.makeTestImage(width: 48, height: 48)
        store.add(.image(testImage, testImage.pngDataForTest))
        store.waitForWriteToComplete()

        let item = store.items[0]

        // First sync call decodes and caches
        let first = store.thumbnail(for: item, maxPixelSize: 24)
        XCTAssertNotNil(first)

        // Second sync call hits cache
        let second = store.thumbnail(for: item, maxPixelSize: 24)
        XCTAssertTrue(first === second, "Repeated sync calls should return the cached instance")
    }
}
