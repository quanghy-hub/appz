import AppKit
import AppzClipboard
import XCTest

@MainActor
final class ClipboardDiskStoreSecurityAndAtomicTests: XCTestCase {
    func testPOSIXPermissionsAndBackupExclusion() throws {
        let storageDir = TestHelpers.temporaryDirectory()
        let store = ClipboardHistoryStore(limit: 10, storageDirectory: storageDir)

        let image = TestHelpers.makeTestImage(width: 16, height: 16)
        store.add(.image(image, image.pngDataForTest))
        store.add(.text("manifest item"))
        store.waitForWriteToComplete()

        // Check directory permissions
        let dirAttrs = try FileManager.default.attributesOfItem(atPath: storageDir.path)
        let dirPosix = (dirAttrs[.posixPermissions] as? NSNumber)?.intValue
        XCTAssertEqual(dirPosix, 0o700)

        // Check excluded from backup
        let resourceValues = try storageDir.resourceValues(forKeys: [.isExcludedFromBackupKey])
        XCTAssertEqual(resourceValues.isExcludedFromBackup, true)

        // Check manifest permissions
        let manifestPath = storageDir.appendingPathComponent("manifest.json").path
        let manifestAttrs = try FileManager.default.attributesOfItem(atPath: manifestPath)
        let manifestPosix = (manifestAttrs[.posixPermissions] as? NSNumber)?.intValue
        XCTAssertEqual(manifestPosix, 0o600)

        // Check image file permissions
        guard let imageFileName = store.items.first(where: { $0.kind == .image })?.imageFileName else {
            XCTFail("Missing image file")
            return
        }
        let imagePath = storageDir.appendingPathComponent("Images/\(imageFileName)").path
        let imageAttrs = try FileManager.default.attributesOfItem(atPath: imagePath)
        let imagePosix = (imageAttrs[.posixPermissions] as? NSNumber)?.intValue
        XCTAssertEqual(imagePosix, 0o600)
    }

    func testCorruptManifestBackupAtomicallyWritten() throws {
        let storageDir = TestHelpers.temporaryDirectory()
        try FileManager.default.createDirectory(at: storageDir, withIntermediateDirectories: true)
        let manifestURL = storageDir.appendingPathComponent("manifest.json")
        try "{ bad json".write(to: manifestURL, atomically: true, encoding: .utf8)

        let diskStore = ClipboardHistoryDiskStore(storageDirectory: storageDir)
        let result = diskStore.loadManifest()
        diskStore.waitForWriteToComplete()

        guard case .corrupt = result else {
            XCTFail("Expected corrupt result")
            return
        }

        let contents = try FileManager.default.contentsOfDirectory(atPath: storageDir.path)
        let backupFile = contents.first { $0.hasPrefix("manifest.corrupt-") && $0.hasSuffix(".json") }
        XCTAssertNotNil(backupFile)

        if let backupFile {
            let backupPath = storageDir.appendingPathComponent(backupFile).path
            let attrs = try FileManager.default.attributesOfItem(atPath: backupPath)
            let posix = (attrs[.posixPermissions] as? NSNumber)?.intValue
            XCTAssertEqual(posix, 0o600)

            let backupContent = try String(contentsOfFile: backupPath, encoding: .utf8)
            XCTAssertEqual(backupContent, "{ bad json")
        }
    }

    func testCleanupOrphanedImagesUsesInjectedFileManager() throws {
        let storageDir = TestHelpers.temporaryDirectory()
        let customFM = FileManager()
        let diskStore = ClipboardHistoryDiskStore(storageDirectory: storageDir, fileManager: customFM)
        _ = diskStore.createDirectories()

        let imageURL = storageDir.appendingPathComponent("Images/orphan.png")
        try "dummy".write(to: imageURL, atomically: true, encoding: .utf8)
        XCTAssertTrue(customFM.fileExists(atPath: imageURL.path))

        diskStore.cleanupOrphanedImages(validImageNames: [])
        diskStore.waitForWriteToComplete()

        XCTAssertFalse(customFM.fileExists(atPath: imageURL.path))
    }

    func testStoreDeallocatesAndDoesNotRetainSelfInSaveCompletion() {
        weak var weakStore: ClipboardHistoryStore?
        let storageDir = TestHelpers.temporaryDirectory()
        autoreleasepool {
            let store = ClipboardHistoryStore(limit: 10, storageDirectory: storageDir)
            store.add(.text("Temporary item"))
            weakStore = store
        }
        XCTAssertNil(weakStore, "ClipboardHistoryStore should deallocate when no external references exist")
    }
}
