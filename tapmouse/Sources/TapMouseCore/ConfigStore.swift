import Foundation

public final class ConfigStore: @unchecked Sendable {
    public let fileURL: URL

    // MARK: - State (lock, không phải DispatchQueue sync)

    private let stateLock = NSLock()
    private var _lastLoadDiagnostics = ConfigLoadDiagnostics()

    // MARK: - Serial write pipeline

    /// Queue tuần tự riêng cho I/O đĩa: `save(_:)` chỉ encode + enqueue rồi trả về, không thread nào
    /// (đặc biệt là main thread trong `AppDelegate.saveConfig`) phải chờ đĩa.
    private let writeQueue = DispatchQueue(label: "tapmouse.configstore.write", qos: .utility)
    private let pendingWritesCondition = NSCondition()
    private var pendingWriteCount = 0

    public init(fileURL: URL = ConfigStore.defaultFileURL()) {
        self.fileURL = fileURL
    }

    public static func defaultFileURL() -> URL {
        let applicationSupport = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first ?? FileManager.default.homeDirectoryForCurrentUser

        return applicationSupport
            .appendingPathComponent("TapMouse", isDirectory: true)
            .appendingPathComponent("config.json")
    }

    private func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }

    private func makeDecoder(recorder: ConfigDecodeRecorder? = nil) -> JSONDecoder {
        let decoder = JSONDecoder()
        if let recorder {
            decoder.userInfo[.configLoadRecorder] = recorder
        }
        return decoder
    }

    // MARK: - Diagnostics

    /// Chẩn đoán của lần `load()`/`loadWithReport()`/`loadRecovering()` gần nhất.
    /// `load()` KHÔNG được coi là thành công trọn vẹn khi diagnostics này không sạch.
    public var lastLoadDiagnostics: ConfigLoadDiagnostics {
        withStateLock { _lastLoadDiagnostics }
    }

    /// Tương thích API cũ (`AppDelegate` đọc báo cáo này).
    public var lastLoadReport: ConfigLoadReport {
        lastLoadDiagnostics.report
    }

    private func withStateLock<T>(_ body: () -> T) -> T {
        stateLock.lock()
        defer { stateLock.unlock() }
        return body()
    }

    private func setDiagnostics(_ diagnostics: ConfigLoadDiagnostics) {
        withStateLock { _lastLoadDiagnostics = diagnostics }
    }

    // MARK: - Load

    public func load() throws -> AppConfig {
        try loadWithReport().config
    }

    /// Như `load()` nhưng trả kèm báo cáo để caller hiển thị/log được.
    public func loadWithReport() throws -> ConfigLoadResult {
        do {
            let loaded = try readBestAvailable()
            publish(loaded)
            return loaded.result
        } catch {
            let diagnostics = ConfigLoadDiagnostics(
                source: .defaults,
                report: .init(),
                errorDescription: error.localizedDescription
            )
            setDiagnostics(diagnostics)
            let message = "Config load failed (\(error.localizedDescription)); using defaults"
            TapMouseFileLog.shared.write(message)
            fputs("[TapMouse] \(message)\n", stderr)
            throw error
        }
    }

    /// Như `load()` nhưng KHÔNG bao giờ throw: decode lỗi mà không có backup dùng được → `defaults`,
    /// và lỗi vẫn được phơi ra qua `lastLoadDiagnostics` (không mất dữ liệu âm thầm).
    @discardableResult
    public func loadRecovering() -> AppConfig {
        do {
            return try load()
        } catch {
            return .default
        }
    }

    /// Kết quả đọc kèm nguồn — giữ trên stack để `load()` không cần state chia sẻ giữa các thread.
    private struct LoadedConfig {
        var result: ConfigLoadResult
        var source: ConfigLoadDiagnostics.Source
    }

    private struct DecodedConfig {
        var config: AppConfig
        var report: ConfigLoadReport
    }

    /// Đọc `config.json`; hỏng → backup file hỏng, restore `config.previous.json` (ghi lại thành
    /// `config.json`), cuối cùng mới throw để caller rơi về defaults.
    private func readBestAvailable() throws -> LoadedConfig {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            if let previous = try? readPreviousBackup() {
                return previous
            }
            return LoadedConfig(result: ConfigLoadResult(config: .default, report: .init()), source: .defaults)
        }

        let data: Data
        do {
            data = try Data(contentsOf: fileURL)
        } catch {
            if let previous = try? readPreviousBackup() {
                return previous
            }
            return LoadedConfig(result: ConfigLoadResult(config: .default, report: .init()), source: .defaults)
        }

        do {
            let decoded = try decode(data)
            return LoadedConfig(
                result: ConfigLoadResult(config: decoded.config, report: decoded.report),
                source: .configFile
            )
        } catch {
            let backupURL = try? writeBackup(data: data, prefix: "config-decode-failed")
            try? pruneBackups()

            if let previous = try? readPreviousBackup() {
                fputs("[TapMouse] Failed to decode config.json; fell back to config.previous.json: \(error)\n", stderr)
                return previous
            }

            throw ConfigStoreError.decodeFailed(error, backupURL: backupURL)
        }
    }

    /// Đọc `.bak` (config tốt gần nhất) và restore lại thành `config.json` để lần chạy sau không
    /// phải đi qua đường fallback nữa.
    private func readPreviousBackup() throws -> LoadedConfig {
        guard FileManager.default.fileExists(atPath: previousFileURL.path) else {
            throw ConfigStoreError.backupUnavailable(path: previousFileURL.path)
        }
        let previousData = try Data(contentsOf: previousFileURL)
        let decoded = try decode(previousData)
        do {
            try atomicWrite(previousData, to: fileURL)
        } catch {
            fputs("[TapMouse] Could not restore config.json from backup: \(error)\n", stderr)
        }
        return LoadedConfig(
            result: ConfigLoadResult(config: decoded.config, report: decoded.report),
            source: .previousBackup
        )
    }

    private func decode(_ data: Data) throws -> DecodedConfig {
        let recorder = ConfigDecodeRecorder()
        let config = try makeDecoder(recorder: recorder).decode(AppConfig.self, from: data)
        return DecodedConfig(config: config, report: recorder.report)
    }

    /// Ghi nhận + log báo cáo để không bao giờ "im lặng mất dữ liệu".
    private func publish(_ loaded: LoadedConfig) {
        let result = loaded.result
        let source = loaded.source
        setDiagnostics(ConfigLoadDiagnostics(source: source, report: result.report))

        if let migratedFrom = result.report.migratedFromVersion {
            TapMouseFileLog.shared.write(
                "Migrated config schema version \(migratedFrom) → \(AppConfig.currentVersion)"
            )
        }

        guard !result.report.isClean else { return }

        let message = "Loaded \(sourceDescription(source)) with \(result.report.droppedCount) dropped/invalid setting(s): "
            + result.report.summary
        TapMouseFileLog.shared.write(message)
        fputs("[TapMouse] \(message)\n", stderr)
    }

    private func sourceDescription(_ source: ConfigLoadDiagnostics.Source) -> String {
        switch source {
        case .defaults: "defaults"
        case .configFile: "config.json"
        case .previousBackup: "config.previous.json"
        }
    }

    // MARK: - Save

    /// Lưu config. Encode chạy ngay trên caller nhưng **không có I/O đĩa**: dữ liệu được đưa vào
    /// queue ghi tuần tự riêng, nên main thread (AppDelegate) không bao giờ chờ đĩa.
    /// Chỉ throw lỗi encode; lỗi I/O được log qua `TapMouseFileLog` (không nuốt im lặng).
    public func save(_ config: AppConfig) throws {
        let data = try makeEncoder().encode(config)
        enqueueWrite(data)
    }

    /// Chờ toàn bộ write đang xếp hàng ghi xong (test, lúc thoát app). Không dùng trên hot path:
    /// nó block caller cho tới khi đĩa xong.
    public func flushPendingWrites() {
        pendingWritesCondition.lock()
        while pendingWriteCount > 0 {
            pendingWritesCondition.wait()
        }
        pendingWritesCondition.unlock()
    }

    private func enqueueWrite(_ data: Data) {
        pendingWritesCondition.lock()
        pendingWriteCount += 1
        pendingWritesCondition.unlock()

        writeQueue.async { [self] in
            defer { finishPendingWrite() }
            do {
                try persist(data)
            } catch {
                let message = "Could not save TapMouse config: \(error.localizedDescription)"
                TapMouseFileLog.shared.write(message)
                fputs("[TapMouse] \(message)\n", stderr)
            }
        }
    }

    private func finishPendingWrite() {
        pendingWritesCondition.lock()
        pendingWriteCount -= 1
        if pendingWriteCount == 0 {
            pendingWritesCondition.broadcast()
        }
        pendingWritesCondition.unlock()
    }
}
