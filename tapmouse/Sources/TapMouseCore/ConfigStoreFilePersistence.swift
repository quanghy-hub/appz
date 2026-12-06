import Foundation

/// `DateFormatter` cho tên file backup config. Không thread-safe → luôn đi qua lock bên dưới.
private let configBackupDateFormatter: DateFormatter = {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = "yyyyMMdd-HHmmss-SSS"
    return formatter
}()

private let configBackupDateFormatterLock = NSLock()

private func configBackupTimestamp() -> String {
    configBackupDateFormatterLock.lock()
    defer { configBackupDateFormatterLock.unlock() }
    return configBackupDateFormatter.string(from: Date())
}

/// Phần chạm đĩa của `ConfigStore`: atomic write, `.bak` gần nhất (`config.previous.json`) và backup
/// có timestamp trong thư mục `Backups/`.
extension ConfigStore {
    /// `.bak` của config tốt gần nhất (tên cũ `config.previous.json` để tương thích config đã có).
    var previousFileURL: URL {
        fileURL.deletingLastPathComponent().appendingPathComponent("config.previous.json")
    }

    var backupDirectoryURL: URL {
        fileURL.deletingLastPathComponent().appendingPathComponent("Backups", isDirectory: true)
    }

    /// Chạy trên `writeQueue` (tuần tự): nhờ vậy thứ tự "đọc bản cũ → ghi .bak → ghi bản mới"
    /// không bao giờ bị hai writer chen vào giữa.
    func persist(_ data: Data) throws {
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
    func writeBackup(data: Data, prefix: String) throws -> URL {
        try FileManager.default.createDirectory(at: backupDirectoryURL, withIntermediateDirectories: true)
        let backupURL = backupDirectoryURL.appendingPathComponent("\(prefix)-\(configBackupTimestamp()).json")
        try atomicWrite(data, to: backupURL)
        return backupURL
    }

    func pruneBackups(maxCount: Int = TapMouseConstants.configBackupMaxCount) throws {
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
}
