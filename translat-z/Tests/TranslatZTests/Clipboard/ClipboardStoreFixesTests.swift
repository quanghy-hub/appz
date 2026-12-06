import AppKit
import AppzClipboard
import XCTest

final class ClipboardStoreFixesTests: XCTestCase {
    private var tempDirectory: URL!

    override func setUp() {
        super.setUp()
        tempDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("ClipboardStoreFixesTests-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: tempDirectory, withIntermediateDirectories: true)
    }

    override func tearDown() {
        if let tempDirectory {
            try? FileManager.default.removeItem(at: tempDirectory)
        }
        super.tearDown()
    }

    // MARK: - Claim 1: removeImageFile on non-existent file

    func testRemoveImageFileWhenFileDoesNotExistReturnsNil() {
        let diskStore = ClipboardHistoryDiskStore(storageDirectory: tempDirectory)
        let issue = diskStore.removeImageFile(fileName: "non-existent-file.png")
        XCTAssertNil(issue, "removeImageFile should return nil when file does not exist")
    }

    func testRemoveImageFileWhenFileExistsDeletesAndReturnsNil() throws {
        let diskStore = ClipboardHistoryDiskStore(storageDirectory: tempDirectory)
        _ = diskStore.createDirectories()
        let imagesDir = tempDirectory.appendingPathComponent("Images", isDirectory: true)
        let fileURL = imagesDir.appendingPathComponent("test-file.png")
        try Data([1, 2, 3]).write(to: fileURL)

        XCTAssertTrue(FileManager.default.fileExists(atPath: fileURL.path))
        let issue = diskStore.removeImageFile(fileName: "test-file.png")
        XCTAssertNil(issue)
        XCTAssertFalse(FileManager.default.fileExists(atPath: fileURL.path))
    }

    func testRemoveImageFileErrorReturnsPersistenceIssue() throws {
        let diskStore = ClipboardHistoryDiskStore(storageDirectory: tempDirectory)
        _ = diskStore.createDirectories()
        let imagesDir = tempDirectory.appendingPathComponent("Images", isDirectory: true)
        let dirURL = imagesDir.appendingPathComponent("locked-dir.png")
        try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
        let nestedURL = dirURL.appendingPathComponent("nested.txt")
        try Data([1]).write(to: nestedURL)
        // Make directory read-only (0o555) so removeItem of child/dir fails
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: dirURL.path)
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dirURL.path)
        }

        let issue = diskStore.removeImageFile(fileName: "locked-dir.png")
        XCTAssertNotNil(issue)
        if case let .imageCleanupFailed(detail)? = issue {
            XCTAssertFalse(detail.isEmpty)
        } else {
            XCTFail("Expected imageCleanupFailed issue")
        }
    }

    // MARK: - Claim 3: ClipboardHistoryItemFactory.textItem characterization & parameter trusting

    func testTextItemShortText() {
        let text = "Hello, world!"
        let item = ClipboardHistoryItemFactory.textItem(text: text, origin: .clipboard)
        XCTAssertEqual(item.text, text)
        XCTAssertFalse(item.isTruncated)
    }

    func testTextItemExactly50000() {
        let text = String(repeating: "a", count: 50000)
        let item = ClipboardHistoryItemFactory.textItem(text: text, origin: .clipboard)
        XCTAssertEqual(item.text?.count, 50000)
        XCTAssertFalse(item.isTruncated)
    }

    func testTextItem50001TruncatesWhenNotSupplied() {
        let text = String(repeating: "b", count: 50001)
        let item = ClipboardHistoryItemFactory.textItem(text: text, origin: .clipboard)
        XCTAssertEqual(item.text?.count, 50000)
        XCTAssertTrue(item.isTruncated)
    }

    func testTextItemTrustsSuppliedIsTruncatedFalseEvenForLongText() {
        let text = String(repeating: "c", count: 50001)
        let item = ClipboardHistoryItemFactory.textItem(text: text, origin: .clipboard, isTruncated: false)
        XCTAssertEqual(item.text, text, "Factory should trust rawText when isTruncated is passed")
        XCTAssertFalse(item.isTruncated)
    }

    func testTextItemTrustsSuppliedIsTruncatedTrueForShortText() {
        let text = "Short"
        let item = ClipboardHistoryItemFactory.textItem(text: text, origin: .clipboard, isTruncated: true)
        XCTAssertEqual(item.text, "Short")
        XCTAssertTrue(item.isTruncated)
    }

    // MARK: - Claim 2: simulateImageWriteFailure thread safety

    func testSimulateImageWriteFailureConcurrentAccess() {
        let diskStore = ClipboardHistoryDiskStore(storageDirectory: tempDirectory)
        let group = DispatchGroup()

        for i in 0 ..< 100 {
            group.enter()
            DispatchQueue.global().async {
                diskStore.simulateImageWriteFailure = (i % 2 == 0)
                _ = diskStore.simulateImageWriteFailure
                group.leave()
            }
        }

        group.wait()
    }

    // MARK: - Claim 4: LiveScreencaptureProcess terminationHandler lock

    func testLiveScreencaptureProcessTerminationHandlerAccess() {
        let launcher = ScreencaptureProcessLauncher.live
        let process = launcher.makeProcess(arguments: ["-h"])
        XCTAssertFalse(process.isRunning)
        XCTAssertNil(process.terminationHandler)

        let exp = expectation(description: "handler")
        exp.isInverted = true
        process.terminationHandler = { _ in
            exp.fulfill()
        }
        XCTAssertNotNil(process.terminationHandler)
        process.terminate()
        XCTAssertFalse(process.isRunning)
        wait(for: [exp], timeout: 0.05)
    }

    // MARK: - Claim 5: backupCorruptManifest on ioQueue

    func testBackupCorruptManifestCopiesOnIOQueue() throws {
        let manifestURL = tempDirectory.appendingPathComponent("manifest.json")
        try "{ bad json".write(to: manifestURL, atomically: true, encoding: .utf8)

        let diskStore = ClipboardHistoryDiskStore(storageDirectory: tempDirectory)
        let result = diskStore.loadManifest()

        guard case .corrupt = result else {
            XCTFail("Expected corrupt manifest result")
            return
        }

        diskStore.waitForWriteToComplete()

        let contents = try FileManager.default.contentsOfDirectory(atPath: tempDirectory.path)
        let backupFile = contents.first { $0.hasPrefix("manifest.corrupt-") && $0.hasSuffix(".json") }
        XCTAssertNotNil(backupFile)
    }
}
