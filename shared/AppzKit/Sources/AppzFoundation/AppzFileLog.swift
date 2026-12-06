import Foundation

/// File log dùng chung: ghi bất đồng bộ, tự xoay vòng theo kích thước và giữ các bản cũ `.1`, `.2`…
///
/// Gộp hai bản trước đây của TapMouse và Dictation-Z: giữ file mở lâu dài, chỉ `stat` đường dẫn thưa
/// (file bị xoá từ bên ngoài thì mở lại), và có thể đặt quyền POSIX cho file log.
public final class AppzFileLog: @unchecked Sendable {
    public struct Configuration: Sendable {
        public var fileURL: URL
        public var maxFileSize: UInt64
        public var maxBackupCount: Int
        /// Khoảng cách tối thiểu giữa hai lần kiểm tra file còn tồn tại (0 = kiểm tra mỗi dòng).
        public var pathCheckInterval: TimeInterval
        /// Quyền POSIX của file log (ví dụ `0o600`); nil = giữ quyền mặc định.
        public var filePermissions: Int?
        /// Tiền tố trong mỗi dòng, ví dụ "TapMouse".
        public var tag: String?
        public var queueLabel: String

        public init(
            fileURL: URL,
            maxFileSize: UInt64 = 1_000_000,
            maxBackupCount: Int = 3,
            pathCheckInterval: TimeInterval = 10,
            filePermissions: Int? = nil,
            tag: String? = nil,
            queueLabel: String = "appz.file-log"
        ) {
            self.fileURL = fileURL
            self.maxFileSize = maxFileSize
            self.maxBackupCount = maxBackupCount
            self.pathCheckInterval = pathCheckInterval
            self.filePermissions = filePermissions
            self.tag = tag
            self.queueLabel = queueLabel
        }
    }

    private let configuration: Configuration
    private let queue: DispatchQueue
    private let formatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    // Chỉ dùng trên `queue`: giữ file mở và tự đếm kích thước để không phải mở/stat/đóng file mỗi dòng.
    private var handle: FileHandle?
    private var currentSize: UInt64 = 0
    private var lastPathCheck = Date.distantPast

    public init(configuration: Configuration) {
        self.configuration = configuration
        queue = DispatchQueue(label: configuration.queueLabel, qos: .utility)
    }

    public func write(_ message: String) {
        let date = Date()
        queue.async { [self] in
            let tag = configuration.tag.map { " [\($0)]" } ?? ""
            let line = "\(formatter.string(from: date))\(tag) \(message)\n"
            guard let data = line.data(using: .utf8) else { return }
            do {
                try openedHandle(now: date).write(contentsOf: data)
                currentSize += UInt64(data.count)
                if currentSize > configuration.maxFileSize {
                    rotate()
                }
            } catch {
                closeHandle()
                fputs("[\(configuration.tag ?? "AppzFileLog")] Could not write log: \(error)\n", stderr)
            }
        }
    }

    /// Chờ các dòng đang xếp hàng ghi xong rồi đóng file (dùng lúc thoát app hoặc trong test).
    public func flushSync() {
        queue.sync { closeHandle() }
    }

    private func openedHandle(now: Date) throws -> FileHandle {
        // File bị xoá hoặc đổi tên từ bên ngoài thì mở lại ở đường dẫn gốc; kiểm tra thưa để không stat mỗi dòng.
        if handle != nil, now.timeIntervalSince(lastPathCheck) >= configuration.pathCheckInterval {
            lastPathCheck = now
            if !FileManager.default.fileExists(atPath: configuration.fileURL.path) {
                closeHandle()
            }
        }
        if let handle {
            return handle
        }

        let manager = FileManager.default
        try manager.createDirectory(at: configuration.fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let path = configuration.fileURL.path
        if !manager.fileExists(atPath: path) {
            var attributes: [FileAttributeKey: Any] = [:]
            if let permissions = configuration.filePermissions {
                attributes[.posixPermissions] = permissions
            }
            manager.createFile(atPath: path, contents: nil, attributes: attributes)
        } else if let permissions = configuration.filePermissions {
            try? manager.setAttributes([.posixPermissions: permissions], ofItemAtPath: path)
        }
        let opened = try FileHandle(forWritingTo: configuration.fileURL)
        currentSize = try opened.seekToEnd()
        handle = opened
        lastPathCheck = now
        return opened
    }

    private func closeHandle() {
        try? handle?.close()
        handle = nil
        currentSize = 0
    }

    /// `name.log` -> `.1` -> `.2` … -> `.maxBackupCount`; bản cũ nhất bị xoá trước.
    private func rotate() {
        closeHandle()
        let directory = configuration.fileURL.deletingLastPathComponent()
        let name = configuration.fileURL.lastPathComponent
        func backup(_ index: Int) -> URL {
            directory.appendingPathComponent("\(name).\(index)")
        }

        try? FileManager.default.removeItem(at: backup(configuration.maxBackupCount))
        for index in stride(from: configuration.maxBackupCount - 1, through: 1, by: -1)
            where FileManager.default.fileExists(atPath: backup(index).path)
        {
            try? FileManager.default.moveItem(at: backup(index), to: backup(index + 1))
        }
        do {
            try FileManager.default.moveItem(at: configuration.fileURL, to: backup(1))
        } catch {
            fputs("[\(configuration.tag ?? "AppzFileLog")] Could not rotate log: \(error)\n", stderr)
        }
        for index in (configuration.maxBackupCount + 1) ... (configuration.maxBackupCount + 2) {
            try? FileManager.default.removeItem(at: backup(index))
        }
    }
}
