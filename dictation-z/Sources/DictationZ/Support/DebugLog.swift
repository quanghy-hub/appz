import AppzFoundation
import Foundation

/// Log tạm thời ra file để chẩn đoán trên máy thật (app chạy không có terminal).
///
/// Dùng `AppzFileLog` dùng chung: file giới hạn ~1 MB, bản cũ thành `debug.log.1`, quyền 0600.
enum DebugLog {
    /// Ngưỡng xoay vòng file log (~1 MB).
    static let maxFileSize = 1_000_000

    static let fileURL: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("DictationZ", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("debug.log")
    }()

    /// Ghi một dòng log; trả về ngay, phần ghi đĩa chạy trên queue riêng.
    static func write(_ message: String) {
        sink.write(message)
    }

    /// Ghi nốt các dòng còn chờ xuống đĩa rồi đóng file (gọi ở `applicationWillTerminate`).
    static func flushSync() {
        sink.flushSync()
    }

    private static let sink = AppzFileLog(configuration: .init(
        fileURL: fileURL,
        maxFileSize: UInt64(maxFileSize),
        maxBackupCount: 1,
        pathCheckInterval: 10,
        filePermissions: 0o600,
        tag: nil,
        queueLabel: "com.best.dictationz.debuglog"
    ))
}
