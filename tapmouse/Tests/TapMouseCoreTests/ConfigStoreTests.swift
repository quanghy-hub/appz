@testable import TapMouseCore
import XCTest

final class ConfigStoreTests: XCTestCase {
    private var tempURL: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        tempURL = tmpDir.appendingPathComponent("config.json")
    }

    override func tearDown() {
        if let url = tempURL {
            try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
        }
        super.tearDown()
    }

    func testDefaultLoadWhenFileMissing() throws {
        let store = ConfigStore(fileURL: tempURL)
        let config = try store.load()
        XCTAssertEqual(config, AppConfig.default)
    }

    func testSaveAndLoadRoundTrip() throws {
        let store = ConfigStore(fileURL: tempURL)
        var config = AppConfig.default
        config.general.launchAtLogin = true
        config.mouseScroll.invertWheelDirection = true
        try store.save(config)
        let loaded = try store.load()
        XCTAssertTrue(loaded.general.launchAtLogin)
        XCTAssertTrue(loaded.mouseScroll.invertWheelDirection)
    }

    func testSaveCreatesPreviousBackup() throws {
        let store = ConfigStore(fileURL: tempURL)
        try store.save(AppConfig.default)
        var modified = AppConfig.default
        modified.general.launchAtLogin = true
        try store.save(modified)
        let previousURL = tempURL.deletingLastPathComponent().appendingPathComponent("config.previous.json")
        XCTAssertTrue(FileManager.default.fileExists(atPath: previousURL.path))
    }

    func testDecodeFailureCreatesBackupAndThrows() throws {
        let store = ConfigStore(fileURL: tempURL)
        let badData = Data("not json".utf8)
        try FileManager.default.createDirectory(at: tempURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try badData.write(to: tempURL)
        XCTAssertThrowsError(try store.load()) { error in
            guard let storeError = error as? ConfigStoreError else {
                XCTFail("Expected ConfigStoreError, got \(error)")
                return
            }
            guard case let .decodeFailed(_, backupURL) = storeError, let url = backupURL else {
                XCTFail("Expected decodeFailed with backupURL, got \(storeError)")
                return
            }
            XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
        }
    }

    func testPruneKeepsMaxCount() throws {
        let store = ConfigStore(fileURL: tempURL)
        try store.save(AppConfig.default)
        let backupDir = tempURL.deletingLastPathComponent().appendingPathComponent("Backups", isDirectory: true)
        // create 45 fake backups
        try FileManager.default.createDirectory(at: backupDir, withIntermediateDirectories: true)
        for index in 0 ..< 45 {
            let url = backupDir.appendingPathComponent("config-test\(index).json")
            try Data("{}".utf8).write(to: url)
            // stagger modification dates
            try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: Double(-index * 60))], ofItemAtPath: url.path)
        }
        var modified = AppConfig.default
        modified.general.launchAtLogin = true
        try store.save(modified)
        let contents = try FileManager.default.contentsOfDirectory(atPath: backupDir.path)
        XCTAssertLessThanOrEqual(contents.count, 40)
    }

    func testLossyDecodingKeepsValidMappings() throws {
        let json = """
        {"general":{"launchAtLogin":false},"holdCombo":{"layers":[]},
        "buttonActions":{"profiles":[]},"trackpad":{"mappings":[{"gesture":{"fingerCount":3,"kind":"tap"},
        "enabled":true,"action":{"kind":"catalogAction","actionId":"mission_control"}}]}}
        """
        let store = ConfigStore(fileURL: tempURL)
        try FileManager.default.createDirectory(at: tempURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(json.utf8).write(to: tempURL)
        let loaded = try store.load()
        let mapping = loaded.trackpad.mappings.first { $0.gesture == TrackpadGestureID(fingerCount: .three, kind: .tap) }
        XCTAssertEqual(mapping?.enabled, true)
        XCTAssertEqual(mapping?.action, .catalogAction(actionId: "mission_control"))
    }
}
