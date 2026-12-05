import Foundation

/// Log tạm thời ra file để chẩn đoán trên máy thật (app chạy không có terminal).
///
/// File bị giới hạn ~1 MB: vượt ngưỡng thì bản cũ được đổi tên thành `debug.log.1` và file mới bắt đầu từ đầu,
/// nên log không phình vô hạn trên máy người dùng. File tạo với quyền 0600 (chỉ user hiện tại đọc được).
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
        sink.append(message)
    }

    /// Ghi nốt các dòng còn chờ xuống đĩa rồi đóng file.
    /// Cần được gọi ở `applicationWillTerminate` (thuộc job AppDelegate) để không mất dòng log cuối cùng.
    static func flushSync() {
        sink.flush()
    }

    private static let sink = Sink()

    /// Đích ghi log. `@unchecked Sendable` vì toàn bộ trạng thái chỉ được chạm từ `queue`.
    private final class Sink: @unchecked Sendable {
        private let queue = DispatchQueue(label: "com.best.dictationz.debuglog")
        /// `ISO8601DateFormatter` khá đắt, tạo mỗi dòng thì log thành điểm nóng: giữ một instance, chỉ dùng trên queue.
        private let stampFormatter = ISO8601DateFormatter()
        private var handle: FileHandle?
        private var writtenBytes = 0

        func append(_ message: String) {
            queue.async { [self] in
                let stamp = stampFormatter.string(from: Date())
                writeLine(Data("\(stamp) \(message)\n".utf8))
            }
        }

        /// Chờ mọi dòng đang chờ ghi xong rồi đóng file (dùng lúc thoát app).
        func flush() {
            queue.sync {
                closeHandle()
            }
        }

        private func writeLine(_ data: Data) {
            do {
                let handle = try handleForAppending(nextBytes: data.count)
                try handle.write(contentsOf: data)
                writtenBytes += data.count
            } catch {
                // Log không được phép làm app crash hay chặn luồng chính: bỏ qua, lần sau mở lại file.
                closeHandle()
            }
        }

        /// Trả về handle dùng lâu dài, xoay vòng file trước khi nó vượt ngưỡng.
        private func handleForAppending(nextBytes: Int) throws -> FileHandle {
            if let handle {
                guard writtenBytes + nextBytes > DebugLog.maxFileSize else { return handle }
                rotate()
            }
            return try openHandle()
        }

        private func openHandle() throws -> FileHandle {
            let manager = FileManager.default
            let path = DebugLog.fileURL.path
            if manager.fileExists(atPath: path) {
                try? manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: path)
            } else {
                _ = manager.createFile(atPath: path, contents: nil, attributes: [.posixPermissions: 0o600])
            }
            let handle = try FileHandle(forWritingTo: DebugLog.fileURL)
            let endOffset = try handle.seekToEnd()
            writtenBytes = Int(endOffset)
            self.handle = handle
            return handle
        }

        /// Giữ file cũ thành `debug.log.1` (một bản duy nhất) rồi để lần mở sau tạo file mới.
        private func rotate() {
            closeHandle()
            let manager = FileManager.default
            let backupURL = DebugLog.fileURL.appendingPathExtension("1")
            try? manager.removeItem(at: backupURL)
            try? manager.moveItem(at: DebugLog.fileURL, to: backupURL)
        }

        private func closeHandle() {
            if let handle {
                try? handle.close()
                self.handle = nil
            }
            writtenBytes = 0
        }
    }
}
