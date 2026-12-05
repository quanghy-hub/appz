import Foundation

public final class TapMouseFileLog: @unchecked Sendable {
    public static let shared = TapMouseFileLog()

    private let queue = DispatchQueue(label: "tapmouse.file-log", qos: .utility)
    private let formatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    private let fileURL: URL
    private let maxFileSize: UInt64
    private let maxBackupCount: Int
    private let pathCheckInterval: TimeInterval

    // Chỉ dùng trên `queue`: giữ file mở và tự đếm kích thước để không phải mở/stat/đóng file cho mỗi dòng log.
    private var handle: FileHandle?
    private var currentSize: UInt64 = 0
    private var lastPathCheck = Date.distantPast

    private convenience init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser
        self.init(
            fileURL: appSupport
                .appendingPathComponent("TapMouse", isDirectory: true)
                .appendingPathComponent("tapmouse.log"),
            maxFileSize: TapMouseConstants.logMaxFileSize,
            maxBackupCount: TapMouseConstants.logMaxBackupCount
        )
    }

    init(fileURL: URL, maxFileSize: UInt64, maxBackupCount: Int, pathCheckInterval: TimeInterval = 10) {
        self.fileURL = fileURL
        self.maxFileSize = maxFileSize
        self.maxBackupCount = maxBackupCount
        self.pathCheckInterval = pathCheckInterval
    }

    public func write(_ message: String) {
        let date = Date()
        queue.async { [self] in
            let line = "\(formatter.string(from: date)) [TapMouse] \(message)\n"
            guard let data = line.data(using: .utf8) else { return }
            do {
                try openedHandle(now: date).write(contentsOf: data)
                currentSize += UInt64(data.count)
                if currentSize > maxFileSize {
                    rotate()
                }
            } catch {
                closeHandle()
                fputs("[TapMouse] Could not write log: \(error)\n", stderr)
            }
        }
    }

    /// Chờ các dòng log đang xếp hàng ghi xong (dùng trong test). Dùng semaphore + async barrier thay
    /// vì sync vào queue của log: không hop vào queue và không thể deadlock.
    func flush() {
        let semaphore = DispatchSemaphore(value: 0)
        queue.async { semaphore.signal() }
        semaphore.wait()
    }

    private func openedHandle(now: Date) throws -> FileHandle {
        // File bị xoá hoặc đổi tên từ bên ngoài thì mở lại ở đường dẫn gốc; kiểm tra thưa để không stat mỗi dòng.
        if handle != nil, now.timeIntervalSince(lastPathCheck) >= pathCheckInterval {
            lastPathCheck = now
            if !FileManager.default.fileExists(atPath: fileURL.path) {
                closeHandle()
            }
        }
        if let handle {
            return handle
        }

        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        if !FileManager.default.fileExists(atPath: fileURL.path) {
            FileManager.default.createFile(atPath: fileURL.path, contents: nil)
        }
        let opened = try FileHandle(forWritingTo: fileURL)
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

    /// tapmouse.log -> .1 -> .2 -> ... -> .maxBackupCount. Xoá bản cũ nhất trước, vì moveItem không ghi đè file đích.
    private func rotate() {
        closeHandle()
        let directory = fileURL.deletingLastPathComponent()
        let name = fileURL.lastPathComponent
        func backup(_ index: Int) -> URL {
            directory.appendingPathComponent("\(name).\(index)")
        }

        try? FileManager.default.removeItem(at: backup(maxBackupCount))
        for index in stride(from: maxBackupCount - 1, through: 1, by: -1)
            where FileManager.default.fileExists(atPath: backup(index).path)
        {
            try? FileManager.default.moveItem(at: backup(index), to: backup(index + 1))
        }
        do {
            try FileManager.default.moveItem(at: fileURL, to: backup(1))
        } catch {
            fputs("[TapMouse] Could not rotate log: \(error)\n", stderr)
        }
        for index in (maxBackupCount + 1) ... (maxBackupCount + 2) {
            try? FileManager.default.removeItem(at: backup(index))
        }
    }
}
