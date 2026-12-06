import Foundation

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
