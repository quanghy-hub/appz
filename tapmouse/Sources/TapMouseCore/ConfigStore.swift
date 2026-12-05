import Foundation

public struct AppConfig: Codable, Hashable, Sendable {
    /// Phiên bản schema của `config.json`. Thiếu version (config cũ) → `legacyVersion`, rồi migrate
    /// lên `currentVersion`; nhờ vậy sau này có thể migrate theo version thay vì đoán hình dạng dữ liệu.
    public var version: Int
    public var general: GeneralSettings
    public var holdCombo: HoldComboSettings
    public var buttonActions: ButtonActionSettings
    public var trackpad: TrackpadSettings
    public var mouseScroll: MouseScrollSettings

    public static let currentVersion = 1

    /// Version của config không có trường `version` (schema trước khi có version).
    public static let legacyVersion = 0

    public init(
        version: Int = AppConfig.currentVersion,
        general: GeneralSettings = .default,
        holdCombo: HoldComboSettings = .default,
        buttonActions: ButtonActionSettings = .default,
        trackpad: TrackpadSettings = .default,
        mouseScroll: MouseScrollSettings = .default
    ) {
        self.version = version
        self.general = general
        self.holdCombo = holdCombo
        self.buttonActions = buttonActions
        self.trackpad = trackpad
        self.mouseScroll = mouseScroll
    }

    public static var `default`: AppConfig {
        AppConfig()
    }

    /// Version đã được nâng lên `currentVersion` nếu file ghi version cũ hơn (hoặc không ghi gì).
    /// Không hạ version của config mới hơn (app cũ đọc config mới) để không mất thông tin khi ghi lại.
    public static func migratedVersion(from rawVersion: Int) -> Int {
        rawVersion < currentVersion ? currentVersion : rawVersion
    }

    private enum CodingKeys: String, CodingKey {
        case version
        case general
        case holdCombo
        case buttonActions
        case trackpad
        case mouseScroll
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        // Config cũ không có `version` → `legacyVersion` (0), sau đó migrate lên `currentVersion`.
        let rawVersion = container.decodeLossy(Int.self, forKey: .version, from: decoder, fallback: Self.legacyVersion)
        version = Self.migratedVersion(from: rawVersion)
        if version != rawVersion {
            ConfigDecodeContext.recordMigration(decoder, from: rawVersion)
        }
        general = container.decodeLossy(GeneralSettings.self, forKey: .general, from: decoder, fallback: .default)
        holdCombo = container.decodeLossy(HoldComboSettings.self, forKey: .holdCombo, from: decoder, fallback: .default)
        buttonActions = container.decodeLossy(ButtonActionSettings.self, forKey: .buttonActions, from: decoder, fallback: .default)
        trackpad = container.decodeLossy(TrackpadSettings.self, forKey: .trackpad, from: decoder, fallback: .default)
        mouseScroll = container.decodeLossy(MouseScrollSettings.self, forKey: .mouseScroll, from: decoder, fallback: .default)
        holdCombo.layers = holdCombo.layers.normalizedForAllPrimaryButtons()
        buttonActions.profiles = buttonActions.profiles.normalizedForAllButtons()
        trackpad.mappings = trackpad.mappings.normalizedForAllTrackpadGestures()
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(version, forKey: .version)
        try container.encode(general, forKey: .general)
        try container.encode(holdCombo, forKey: .holdCombo)
        try container.encode(buttonActions, forKey: .buttonActions)
        try container.encode(trackpad, forKey: .trackpad)
        try container.encode(mouseScroll, forKey: .mouseScroll)
    }
}

/// Kết quả load config: config đọc được (có thể đã mất vài mapping) + báo cáo những gì bị bỏ.
public struct ConfigLoadResult: Equatable, Sendable {
    public var config: AppConfig
    public var report: ConfigLoadReport

    public init(config: AppConfig, report: ConfigLoadReport) {
        self.config = config
        self.report = report
    }
}

/// "Sức khoẻ" của lần `load()` gần nhất: config được dựng từ đâu, những mapping/giá trị nào bị bỏ,
/// và lỗi decode (nếu phải restore backup hoặc rơi về default).
///
/// Mục đích: không bao giờ mất dữ liệu một cách âm thầm — caller (UI/log/telemetry) luôn đọc được
/// lý do vì sao config hiện tại khác file trên đĩa.
public struct ConfigLoadDiagnostics: Equatable, Sendable {
    public enum Source: String, Equatable, Sendable {
        /// File chưa tồn tại (lần chạy đầu) — hoặc không có bản nào đọc được.
        case defaults
        /// `config.json`.
        case configFile
        /// `config.previous.json` — bản `.bak` của config tốt gần nhất.
        case previousBackup
    }

    public var source: Source
    public var report: ConfigLoadReport
    public var errorDescription: String?

    public init(
        source: Source = .defaults,
        report: ConfigLoadReport = .init(),
        errorDescription: String? = nil
    ) {
        self.source = source
        self.report = report
        self.errorDescription = errorDescription
    }

    /// Không mất gì và không có lỗi → config đọc được trọn vẹn.
    public var isClean: Bool {
        report.isClean && errorDescription == nil
    }

    public var droppedCount: Int {
        report.droppedCount
    }

    /// Số mapping trackpad bị bỏ khi decode (phần dữ liệu người dùng dễ mất nhất).
    public var droppedMappingCount: Int {
        report.warnings.filter { $0.path.hasPrefix("trackpad.mappings") }.count
    }

    public var migratedFromVersion: Int? {
        report.migratedFromVersion
    }

    public var summary: String {
        report.summary
    }
}

public final class ConfigStore: @unchecked Sendable {
    public let fileURL: URL

    private static let backupDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss-SSS"
        return formatter
    }()

    /// `DateFormatter` không thread-safe → bảo vệ bằng lock (không hop queue, không block executor).
    private static let backupDateFormatterLock = NSLock()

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

    /// `.bak` của config tốt gần nhất (tên cũ `config.previous.json` để tương thích config đã có).
    private var previousFileURL: URL {
        fileURL.deletingLastPathComponent().appendingPathComponent("config.previous.json")
    }

    private var backupDirectoryURL: URL {
        fileURL.deletingLastPathComponent().appendingPathComponent("Backups", isDirectory: true)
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

    /// Chạy trên `writeQueue` (tuần tự): nhờ vậy thứ tự "đọc bản cũ → ghi .bak → ghi bản mới"
    /// không bao giờ bị hai writer chen vào giữa.
    private func persist(_ data: Data) throws {
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)

        if let existingData = try? Data(contentsOf: fileURL), existingData != data {
            do {
                try atomicWrite(existingData, to: previousFileURL)
            } catch {
                fputs("[TapMouse] Could not write previous backup: \(error)\n", stderr)
            }
            do {
                try writeBackup(data: existingData, prefix: "config")
                try pruneBackups()
            } catch {
                fputs("[TapMouse] Could not write backup: \(error)\n", stderr)
            }
        }

        try atomicWrite(data, to: fileURL)
    }

    /// Ghi atomic thật: temp file **cùng thư mục** → `fsync` → `rename` đè lên đích.
    /// Không dùng `Data.write(.atomic)` vì ở đây cần chắc chắn dữ liệu đã xuống đĩa trước khi rename,
    /// để crash giữa chừng luôn còn nguyên config cũ (hoặc config mới hoàn chỉnh).
    func atomicWrite(_ data: Data, to url: URL) throws {
        let directoryURL = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)

        let tempURL = directoryURL.appendingPathComponent(".\(url.lastPathComponent).tmp-\(UUID().uuidString)")
        do {
            guard FileManager.default.createFile(atPath: tempURL.path, contents: nil) else {
                throw ConfigStoreError.writeFailed(path: tempURL.path, reason: "could not create temporary file")
            }
            let handle = try FileHandle(forWritingTo: tempURL)
            defer { try? handle.close() }
            try handle.write(contentsOf: data)
            try handle.synchronize()
            try handle.close()
        } catch {
            try? FileManager.default.removeItem(at: tempURL)
            if let storeError = error as? ConfigStoreError {
                throw storeError
            }
            throw ConfigStoreError.writeFailed(path: tempURL.path, reason: error.localizedDescription)
        }

        guard rename(tempURL.path, url.path) == 0 else {
            let code = errno
            let reason = String(cString: strerror(code))
            try? FileManager.default.removeItem(at: tempURL)
            throw ConfigStoreError.writeFailed(path: url.path, reason: reason)
        }
    }

    @discardableResult
    private func writeBackup(data: Data, prefix: String) throws -> URL {
        try FileManager.default.createDirectory(at: backupDirectoryURL, withIntermediateDirectories: true)
        let backupURL = backupDirectoryURL.appendingPathComponent("\(prefix)-\(Self.backupTimestamp()).json")
        try atomicWrite(data, to: backupURL)
        return backupURL
    }

    private func pruneBackups(maxCount: Int = TapMouseConstants.configBackupMaxCount) throws {
        guard FileManager.default.fileExists(atPath: backupDirectoryURL.path) else {
            return
        }

        let backupURLs = try FileManager.default.contentsOfDirectory(
            at: backupDirectoryURL,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        )
        let datedURLs = backupURLs.map { url in
            let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            return (url: url, date: date)
        }
        let sortedBackupURLs = datedURLs.sorted { $0.date > $1.date }.map(\.url)

        for backupURL in sortedBackupURLs.dropFirst(maxCount) {
            do {
                try FileManager.default.removeItem(at: backupURL)
            } catch {
                fputs("[TapMouse] Could not prune backup \(backupURL.lastPathComponent): \(error)\n", stderr)
            }
        }
    }

    private static func backupTimestamp() -> String {
        backupDateFormatterLock.lock()
        defer { backupDateFormatterLock.unlock() }
        return backupDateFormatter.string(from: Date())
    }
}

public enum ConfigStoreError: Error, LocalizedError {
    case decodeFailed(Error, backupURL: URL?)
    case writeFailed(path: String, reason: String)
    case backupUnavailable(path: String)

    public var errorDescription: String? {
        switch self {
        case let .decodeFailed(error, backupURL):
            let backupMessage = backupURL.map { " Backup saved at \($0.path)." } ?? ""
            return "Could not decode TapMouse config: \(error.localizedDescription).\(backupMessage)"
        case let .writeFailed(path, reason):
            return "Could not write TapMouse config at \(path): \(reason)."
        case let .backupUnavailable(path):
            return "TapMouse config backup is unavailable at \(path)."
        }
    }
}
