import Foundation
@testable import TapMouseCore
import XCTest

final class SettingsCoverageConfigStoreTests: XCTestCase {
    private var tempDirectory: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    }

    func testLoadFallbackToPreviousWhenFileMissing() throws {
        let dir = tempDirectory
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let configFile = dir.appendingPathComponent("config.json")
        let previousFile = dir.appendingPathComponent("config.previous.json")

        var config = AppConfig.default
        config.mouseScroll.invertWheelDirection = true
        let data = try JSONEncoder().encode(config)
        try data.write(to: previousFile)

        let store = ConfigStore(fileURL: configFile)
        let loaded = try store.load()
        XCTAssertTrue(loaded.mouseScroll.invertWheelDirection)
    }

    func testDecodeFailureFallsBackToPreviousFile() throws {
        let dir = tempDirectory
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let configFile = dir.appendingPathComponent("config.json")
        let previousFile = dir.appendingPathComponent("config.previous.json")

        // Corrupt main config
        try Data("corrupt json".utf8).write(to: configFile)

        // Valid previous config
        var prevConfig = AppConfig.default
        prevConfig.general.launchAtLogin = true
        let prevData = try JSONEncoder().encode(prevConfig)
        try prevData.write(to: previousFile)

        let store = ConfigStore(fileURL: configFile)
        let loaded = try store.load()
        XCTAssertTrue(loaded.general.launchAtLogin)

        // Backup directory should have been created with decode failed backup
        let backupsDir = dir.appendingPathComponent("Backups")
        XCTAssertTrue(FileManager.default.fileExists(atPath: backupsDir.path))
    }

    func testDecodeFailureThrowsErrorWhenNoPrevious() throws {
        let dir = tempDirectory
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let configFile = dir.appendingPathComponent("config.json")
        try Data("corrupt json".utf8).write(to: configFile)

        let store = ConfigStore(fileURL: configFile)
        XCTAssertThrowsError(try store.load()) { error in
            guard let configError = error as? ConfigStoreError else {
                XCTFail("Expected ConfigStoreError, got \(error)")
                return
            }
            XCTAssertTrue(configError.localizedDescription.contains("Could not decode TapMouse config"))
        }
    }

    func testSaveGeneratesPreviousAndPrunesBackups() throws {
        let dir = tempDirectory
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let configFile = dir.appendingPathComponent("config.json")
        let previousFile = dir.appendingPathComponent("config.previous.json")
        let store = ConfigStore(fileURL: configFile)

        var config1 = AppConfig.default
        config1.mouseScroll.verticalScrollLines = 5
        try store.save(config1)
        store.flushPendingWrites()
        XCTAssertFalse(FileManager.default.fileExists(atPath: previousFile.path))

        var config2 = config1
        config2.mouseScroll.verticalScrollLines = 7
        try store.save(config2)
        store.flushPendingWrites()
        XCTAssertTrue(FileManager.default.fileExists(atPath: previousFile.path))

        // Saving multiple times generates backups
        for lines in 8 ... 18 {
            var nextConfig = config2
            nextConfig.mouseScroll.verticalScrollLines = lines
            try store.save(nextConfig)
        }
        store.flushPendingWrites()

        let backupsDir = dir.appendingPathComponent("Backups")
        let backups = try FileManager.default.contentsOfDirectory(atPath: backupsDir.path)
        XCTAssertLessThanOrEqual(backups.count, TapMouseConstants.configBackupMaxCount)
    }
}
