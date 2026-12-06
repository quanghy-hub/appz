import Foundation
import XCTest

// MARK: - OfflineModelCleaner tests

final class OfflineModelCleanerTests: XCTestCase {
    private var tempDir: URL!
    private var suiteName: String!
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("OfflineModelCleanerTests_\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        suiteName = "test.cleaner.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: tempDir)
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        tempDir = nil
        super.tearDown()
    }

    private func makeCleaner() -> OfflineModelCleaner {
        OfflineModelCleaner(storageDirectory: tempDir, defaults: defaults)
    }

    private func createFile(_ name: String) throws {
        let url = tempDir.appendingPathComponent(name)
        try Data("legacy content".utf8).write(to: url)
    }

    // MARK: Tests

    func testRemovesAllLegacyFiles() throws {
        for name in OfflineModelCleaner.legacyFileNames {
            try createFile(name)
        }
        let cleaner = makeCleaner()
        let removed = cleaner.run()
        XCTAssertEqual(Set(removed), Set(OfflineModelCleaner.legacyFileNames))
        for name in OfflineModelCleaner.legacyFileNames {
            XCTAssertFalse(
                FileManager.default.fileExists(atPath: tempDir.appendingPathComponent(name).path),
                "File \(name) should have been deleted"
            )
        }
    }

    func testRemovesOnlyLegacyFiles() throws {
        try createFile("engine.glue")
        try createFile("important_user_file.bin")
        let cleaner = makeCleaner()
        let removed = cleaner.run()
        XCTAssertEqual(removed, ["engine.glue"])
        XCTAssertTrue(
            FileManager.default.fileExists(atPath: tempDir.appendingPathComponent("important_user_file.bin").path),
            "Non-legacy file must not be deleted"
        )
    }

    func testNoFilesIsNoop() {
        let cleaner = makeCleaner()
        let removed = cleaner.run()
        XCTAssertTrue(removed.isEmpty)
    }

    func testRunIfNeededRunsOnce() throws {
        try createFile("engine.wasm")
        let cleaner = makeCleaner()

        cleaner.runIfNeeded()
        XCTAssertFalse(FileManager.default.fileExists(atPath: tempDir.appendingPathComponent("engine.wasm").path))

        // Recreate the file; second call should be a no-op
        try createFile("engine.wasm")
        cleaner.runIfNeeded()
        XCTAssertTrue(
            FileManager.default.fileExists(atPath: tempDir.appendingPathComponent("engine.wasm").path),
            "Second runIfNeeded must be a no-op after flag is set"
        )
    }

    func testRunIfNeededSetsFlag() {
        let cleaner = makeCleaner()
        XCTAssertFalse(defaults.bool(forKey: OfflineModelCleaner.defaultsKey))
        cleaner.runIfNeeded()
        XCTAssertTrue(defaults.bool(forKey: OfflineModelCleaner.defaultsKey))
    }

    func testLegacyFileNamesHasExpectedCount() {
        // Guard the exact list; changing it accidentally would be dangerous
        XCTAssertEqual(OfflineModelCleaner.legacyFileNames.count, 5)
        XCTAssertTrue(OfflineModelCleaner.legacyFileNames.contains("engine.glue"))
        XCTAssertTrue(OfflineModelCleaner.legacyFileNames.contains("engine.wasm"))
        XCTAssertTrue(OfflineModelCleaner.legacyFileNames.contains("en-vi_model"))
        XCTAssertTrue(OfflineModelCleaner.legacyFileNames.contains("en-vi_lex"))
        XCTAssertTrue(OfflineModelCleaner.legacyFileNames.contains("en-vi_vocab"))
    }

    func testPartialSetOfFilesRemoved() throws {
        try createFile("en-vi_model")
        try createFile("en-vi_vocab")
        let cleaner = makeCleaner()
        let removed = cleaner.run()
        XCTAssertEqual(Set(removed), ["en-vi_model", "en-vi_vocab"])
    }

    func testRunIsIdempotent() throws {
        try createFile("engine.glue")
        let cleaner = makeCleaner()
        let first = cleaner.run()
        XCTAssertEqual(first, ["engine.glue"])
        let second = cleaner.run()
        XCTAssertTrue(second.isEmpty, "Second run should find nothing to remove")
    }
}
