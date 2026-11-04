import Foundation
@testable import TapMouseCore
import XCTest

final class SettingsCoverageFileLogTests: XCTestCase {
    private var tempDirectory: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    }

    func testLogCleansUpExcessBackupsDuringRotation() throws {
        let dir = tempDirectory
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let logFile = dir.appendingPathComponent("tapmouse.log")
        let excessBackup4 = dir.appendingPathComponent("tapmouse.log.4")
        let excessBackup5 = dir.appendingPathComponent("tapmouse.log.5")

        try Data("excess4".utf8).write(to: excessBackup4)
        try Data("excess5".utf8).write(to: excessBackup5)

        let log = TapMouseFileLog(
            fileURL: logFile,
            maxFileSize: 20,
            maxBackupCount: 3,
            pathCheckInterval: 60
        )

        // Multiple writes to trigger rotation and excess cleanup
        log.write("first log line that is somewhat long")
        log.flush()
        log.write("second log line that triggers another rotation")
        log.flush()

        XCTAssertFalse(FileManager.default.fileExists(atPath: excessBackup4.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: excessBackup5.path))
    }

    func testSharedInstanceExists() {
        XCTAssertNotNil(TapMouseFileLog.shared)
    }

    func testWriteErrorClosesHandleGracefully() {
        let invalidFileURL = URL(fileURLWithPath: "/dev/null/impossible/tapmouse.log")
        let log = TapMouseFileLog(
            fileURL: invalidFileURL,
            maxFileSize: 100,
            maxBackupCount: 1,
            pathCheckInterval: 1
        )
        log.write("should handle error")
        log.flush()
    }

    func testFrequentWritesWithinPathCheckInterval() throws {
        let dir = tempDirectory
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let logFile = dir.appendingPathComponent("tapmouse.log")
        let log = TapMouseFileLog(
            fileURL: logFile,
            maxFileSize: 10000,
            maxBackupCount: 2,
            pathCheckInterval: 1000
        )

        log.write("message 1")
        log.write("message 2")
        log.flush()

        let content = try String(contentsOf: logFile, encoding: .utf8)
        XCTAssertTrue(content.contains("message 1"))
        XCTAssertTrue(content.contains("message 2"))
    }
}
