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
        store.flushPendingWrites()
        let loaded = try store.load()
        XCTAssertTrue(loaded.general.launchAtLogin)
        XCTAssertTrue(loaded.mouseScroll.invertWheelDirection)
    }

    func testSaveCreatesPreviousBackup() throws {
        let store = ConfigStore(fileURL: tempURL)
        try store.save(AppConfig.default)
        store.flushPendingWrites()
        var modified = AppConfig.default
        modified.general.launchAtLogin = true
        try store.save(modified)
        store.flushPendingWrites()
        let previousURL = tempURL.deletingLastPathComponent().appendingPathComponent("config.previous.json")
        XCTAssertTrue(FileManager.default.fileExists(atPath: previousURL.path))
    }

    // MARK: - Atomic write + backup

    /// Save phải atomic: temp file cùng thư mục → fsync → rename, không để lại rác `.tmp-*`.
    func testSaveIsAtomicAndLeavesNoTemporaryFile() throws {
        let store = ConfigStore(fileURL: tempURL)
        var config = AppConfig.default
        config.general.launchAtLogin = true
        try store.save(config)
        store.flushPendingWrites()

        let directory = tempURL.deletingLastPathComponent()
        let names = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        XCTAssertFalse(names.contains { $0.contains(".tmp-") }, "Atomic write must not leave temp files: \(names)")
        XCTAssertTrue(names.contains("config.json"))

        let loaded = try store.load()
        XCTAssertTrue(loaded.general.launchAtLogin)
        XCTAssertEqual(loaded.version, AppConfig.currentVersion)
    }

    /// `.bak` (`config.previous.json`) phải là **config tốt gần nhất** — và được restore lại thành
    /// `config.json` khi file chính hỏng.
    func testSaveKeepsLastGoodConfigAsBackupAndRestoresIt() throws {
        let store = ConfigStore(fileURL: tempURL)
        let previousURL = tempURL.deletingLastPathComponent().appendingPathComponent("config.previous.json")

        var firstConfig = AppConfig.default
        firstConfig.general.launchAtLogin = true
        try store.save(firstConfig)
        store.flushPendingWrites()
        XCTAssertFalse(FileManager.default.fileExists(atPath: previousURL.path), "First save has no previous config yet")

        var secondConfig = firstConfig
        secondConfig.mouseScroll.invertWheelDirection = true
        try store.save(secondConfig)
        store.flushPendingWrites()

        let previousData = try Data(contentsOf: previousURL)
        let previousConfig = try JSONDecoder().decode(AppConfig.self, from: previousData)
        XCTAssertTrue(previousConfig.general.launchAtLogin)
        XCTAssertFalse(previousConfig.mouseScroll.invertWheelDirection, "Backup must hold the previous, not the new config")

        // Config chính hỏng → restore từ `.bak` và ghi lại thành config.json.
        try Data("corrupted config".utf8).write(to: tempURL)
        let recovered = try store.load()
        XCTAssertTrue(recovered.general.launchAtLogin)
        XCTAssertFalse(recovered.mouseScroll.invertWheelDirection)
        XCTAssertEqual(store.lastLoadDiagnostics.source, .previousBackup)

        let restoredData = try Data(contentsOf: tempURL)
        let restored = try JSONDecoder().decode(AppConfig.self, from: restoredData)
        XCTAssertEqual(restored, recovered, "Load must restore the backup into config.json")
    }

    /// `save` không được chặn caller bằng I/O đĩa: đường dẫn không ghi được thì lỗi nằm ở log,
    /// caller vẫn trả về ngay và `flushPendingWrites()` mới là điểm đồng bộ.
    func testSaveDoesNotBlockOnDiskIOAndReportsWriteFailureViaLog() throws {
        let unwritableURL = URL(fileURLWithPath: "/dev/null/impossible/config.json")
        let store = ConfigStore(fileURL: unwritableURL)

        XCTAssertNoThrow(try store.save(AppConfig.default))
        store.flushPendingWrites()
        XCTAssertFalse(FileManager.default.fileExists(atPath: unwritableURL.path))
        XCTAssertEqual(store.loadRecovering(), AppConfig.default)
    }

    // MARK: - Migration

    func testLegacyConfigWithoutVersionMigratesToCurrentVersion() throws {
        let legacyJSON = """
        {"general":{"launchAtLogin":true},"holdCombo":{"layers":[]},
        "buttonActions":{"profiles":[]},"trackpad":{"mappings":[]}}
        """
        try FileManager.default.createDirectory(at: tempURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(legacyJSON.utf8).write(to: tempURL)

        let store = ConfigStore(fileURL: tempURL)
        let loaded = try store.load()
        XCTAssertTrue(loaded.general.launchAtLogin, "Legacy values must be kept")
        XCTAssertEqual(loaded.version, AppConfig.currentVersion)
        XCTAssertEqual(store.lastLoadDiagnostics.source, .configFile)
        XCTAssertEqual(store.lastLoadDiagnostics.migratedFromVersion, AppConfig.legacyVersion)
        XCTAssertEqual(store.lastLoadDiagnostics.droppedMappingCount, 0)

        // Ghi lại phải mang version hiện tại (migrate được đóng dấu xuống đĩa).
        try store.save(loaded)
        store.flushPendingWrites()
        let rawObject = try JSONSerialization.jsonObject(with: Data(contentsOf: tempURL)) as? [String: Any]
        XCTAssertEqual(rawObject?["version"] as? Int, AppConfig.currentVersion)
    }

    /// Version 0 + enum raw value lạ: giá trị lạ thành default (và được báo), các mapping hợp lệ khác
    /// vẫn được giữ, version được migrate.
    func testVersionZeroConfigMigratesAndReportsUnknownEnumRawValues() throws {
        let json = """
        {"version":0,"trackpad":{"captureMode":"someFutureMode","mappings":[
        {"gesture":{"fingerCount":3,"kind":"tap"},"enabled":true,
        "action":{"kind":"catalogAction","actionId":"mission_control"}},
        {"gesture":{"fingerCount":9,"kind":"tap"},"enabled":true}]}}
        """
        try FileManager.default.createDirectory(at: tempURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(json.utf8).write(to: tempURL)

        let store = ConfigStore(fileURL: tempURL)
        let loaded = try store.load()
        let diagnostics = store.lastLoadDiagnostics

        XCTAssertEqual(loaded.version, AppConfig.currentVersion)
        XCTAssertEqual(diagnostics.migratedFromVersion, AppConfig.legacyVersion)
        XCTAssertEqual(loaded.trackpad.captureMode, .privateRawTouch, "Unknown enum raw value must fall back to the default")

        let keptMapping = loaded.trackpad.mapping(for: TrackpadGestureID(fingerCount: .three, kind: .tap))
        XCTAssertEqual(keptMapping?.enabled, true, "A valid mapping next to an invalid one must be kept")
        XCTAssertEqual(keptMapping?.action, .catalogAction(actionId: "mission_control"))

        XCTAssertEqual(diagnostics.droppedMappingCount, 1, "The unknown finger count must be reported as a dropped mapping")
        XCTAssertTrue(
            diagnostics.report.warnings.contains { $0.path == "captureMode" },
            "Unknown capture mode raw value must be reported: \(diagnostics.summary)"
        )
        XCTAssertFalse(diagnostics.isClean)
    }

    /// Decode lỗi và không có `.bak` dùng được: `load()` throw (lỗi được surface), diagnostics ghi lỗi,
    /// và `loadRecovering()` rơi về defaults thay vì mất trắng config.
    func testDecodeFailureSurfacesErrorAndRecoveringLoadFallsBackToDefaults() throws {
        try FileManager.default.createDirectory(at: tempURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: tempURL)

        let store = ConfigStore(fileURL: tempURL)
        XCTAssertThrowsError(try store.load())

        let diagnostics = store.lastLoadDiagnostics
        XCTAssertEqual(diagnostics.source, .defaults)
        XCTAssertNotNil(diagnostics.errorDescription)
        XCTAssertFalse(diagnostics.isClean)

        XCTAssertEqual(store.loadRecovering(), AppConfig.default)
        XCTAssertNotNil(store.lastLoadDiagnostics.errorDescription)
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
        store.flushPendingWrites()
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
        store.flushPendingWrites()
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
