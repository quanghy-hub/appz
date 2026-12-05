@testable import TapMouseCore
import XCTest

final class ConfigStoreResilienceTests: XCTestCase {
    private var tempDir: URL?
    private var tempURL: URL?

    override func setUp() {
        super.setUp()
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        tempDir = dir
        tempURL = dir.appendingPathComponent("config.json")
    }

    override func tearDown() {
        if let dir = tempDir {
            try? FileManager.default.removeItem(at: dir)
        }
        super.tearDown()
    }

    /// Item 1: save should succeed even if Backups directory cannot be written (best-effort backup)
    func testSaveSucceedsWhenBackupDirectoryUnusable() throws {
        guard let url = tempURL, let dir = tempDir else {
            XCTFail("Missing tempURL")
            return
        }
        let store = ConfigStore(fileURL: url)
        try store.save(AppConfig.default)
        store.flushPendingWrites()

        // Make Backups a regular file so directory creation / backup write fails
        let backupDirAsFile = dir.appendingPathComponent("Backups", isDirectory: false)
        try Data("not a directory".utf8).write(to: backupDirAsFile)

        var modified = AppConfig.default
        modified.general.launchAtLogin = true

        // Should not throw even though backup writing fails
        XCTAssertNoThrow(try store.save(modified))
        store.flushPendingWrites()

        // Config file must still have been written
        let loaded = try store.load()
        XCTAssertTrue(loaded.general.launchAtLogin)
    }

    /// Item 2: load should fall back to config.previous.json when config.json is missing
    func testLoadFallsBackToPreviousWhenConfigMissing() throws {
        guard let url = tempURL, let dir = tempDir else {
            XCTFail("Missing tempURL")
            return
        }
        let store = ConfigStore(fileURL: url)
        var previousConfig = AppConfig.default
        previousConfig.general.launchAtLogin = true

        let previousURL = dir.appendingPathComponent("config.previous.json")
        let encoder = JSONEncoder()
        let previousData = try encoder.encode(previousConfig)
        try previousData.write(to: previousURL)

        // config.json does not exist, but previous does
        let loaded = try store.load()
        XCTAssertTrue(loaded.general.launchAtLogin)
    }

    /// Item 2: load should fall back to config.previous.json when config.json decode fails
    func testLoadFallsBackToPreviousWhenConfigDecodeFails() throws {
        guard let url = tempURL, let dir = tempDir else {
            XCTFail("Missing tempURL")
            return
        }
        let store = ConfigStore(fileURL: url)
        var previousConfig = AppConfig.default
        previousConfig.general.launchAtLogin = true

        let previousURL = dir.appendingPathComponent("config.previous.json")
        let encoder = JSONEncoder()
        let previousData = try encoder.encode(previousConfig)
        try previousData.write(to: previousURL)

        // config.json has invalid JSON
        try Data("corrupted json data".utf8).write(to: url)

        let loaded = try store.load()
        XCTAssertTrue(loaded.general.launchAtLogin)

        // Decode-failed backup should still have been created
        let backupDir = dir.appendingPathComponent("Backups", isDirectory: true)
        let contents = (try? FileManager.default.contentsOfDirectory(atPath: backupDir.path)) ?? []
        XCTAssertTrue(contents.contains { $0.hasPrefix("config-decode-failed") })
    }

    /// Item 2: decode failure should call pruneBackups so failed backups don't accumulate
    func testDecodeFailurePrunesBackups() throws {
        guard let url = tempURL, let dir = tempDir else {
            XCTFail("Missing tempURL")
            return
        }
        let store = ConfigStore(fileURL: url)
        let backupDir = dir.appendingPathComponent("Backups", isDirectory: true)
        try FileManager.default.createDirectory(at: backupDir, withIntermediateDirectories: true)

        // Pre-create 45 fake backups
        for index in 0 ..< 45 {
            let backupFile = backupDir.appendingPathComponent("config-old-\(index).json")
            try Data("{}".utf8).write(to: backupFile)
            try FileManager.default.setAttributes(
                [.modificationDate: Date(timeIntervalSinceNow: Double(-index * 60))],
                ofItemAtPath: backupFile.path
            )
        }

        // Corrupted config and NO previous backup
        try Data("bad data".utf8).write(to: url)

        XCTAssertThrowsError(try store.load())

        let contents = try FileManager.default.contentsOfDirectory(atPath: backupDir.path)
        XCTAssertLessThanOrEqual(contents.count, 40)
    }

    /// Item 4: Normalization idempotency
    func testNormalizationIsIdempotent() throws {
        let rawJSON = """
        {
            "holdCombo": { "layers": [] },
            "buttonActions": { "profiles": [] },
            "trackpad": { "mappings": [] }
        }
        """
        let decoded = try JSONDecoder().decode(AppConfig.self, from: Data(rawJSON.utf8))

        // Decoded config should already have normalized layers, profiles, and mappings
        XCTAssertEqual(decoded.holdCombo.layers.count, MouseButton.allCases.count)
        XCTAssertEqual(decoded.buttonActions.profiles.count, MouseButton.allCases.count)
        XCTAssertFalse(decoded.trackpad.mappings.isEmpty)

        // Normalizing again should produce identical results
        let reNormalizedLayers = decoded.holdCombo.layers.normalizedForAllPrimaryButtons()
        XCTAssertEqual(decoded.holdCombo.layers, reNormalizedLayers)

        let reNormalizedProfiles = decoded.buttonActions.profiles.normalizedForAllButtons()
        XCTAssertEqual(decoded.buttonActions.profiles, reNormalizedProfiles)

        let reNormalizedMappings = decoded.trackpad.mappings.normalizedForAllTrackpadGestures()
        XCTAssertEqual(decoded.trackpad.mappings, reNormalizedMappings)
    }

    /// Item 6: ButtonActionTiming invariant preserved via setter clamping
    func testButtonActionTimingClampingPreservesInvariant() {
        var timing = ButtonActionTiming(doubleClickWindowMS: 300, minimumDoubleClickIntervalMS: 100)
        XCTAssertLessThanOrEqual(timing.minimumDoubleClickIntervalMS, timing.doubleClickWindowMS - 40)

        // Lower doubleClickWindowMS so interval must be adjusted downwards
        timing.setDoubleClickWindowMS(200)
        XCTAssertEqual(timing.doubleClickWindowMS, 200)
        XCTAssertLessThanOrEqual(timing.minimumDoubleClickIntervalMS, 160)

        // Attempting to set interval above doubleClickWindowMS - 40 is clamped
        timing.setMinimumDoubleClickIntervalMS(190)
        XCTAssertLessThanOrEqual(timing.minimumDoubleClickIntervalMS, 160)
    }
}
