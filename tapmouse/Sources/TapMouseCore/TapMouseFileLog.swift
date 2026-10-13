import Foundation

public final class TapMouseFileLog: @unchecked Sendable {
    public static let shared = TapMouseFileLog()

    private let queue = DispatchQueue(label: "tapmouse.file-log", qos: .utility)
    private let formatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    private let fileURL: URL
    private let maxFileSize = TapMouseConstants.logMaxFileSize
    private let maxBackupCount = TapMouseConstants.logMaxBackupCount

    private init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser
        fileURL = appSupport
            .appendingPathComponent("TapMouse", isDirectory: true)
            .appendingPathComponent("tapmouse.log")
    }

    public func write(_ message: String) {
        let date = Date()
        queue.async { [self] in
            let line = "\(formatter.string(from: date)) [TapMouse] \(message)\n"
            do {
                try FileManager.default.createDirectory(
                    at: fileURL.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                try rotateIfNeeded()
                if FileManager.default.fileExists(atPath: fileURL.path),
                   let handle = try? FileHandle(forWritingTo: fileURL)
                {
                    defer { try? handle.close() }
                    try handle.seekToEnd()
                    if let data = line.data(using: .utf8) {
                        try handle.write(contentsOf: data)
                    }
                } else {
                    try line.write(to: fileURL, atomically: true, encoding: .utf8)
                }
            } catch {
                fputs("[TapMouse] Could not write log: \(error)\n", stderr)
            }
        }
    }

    private func rotateIfNeeded() throws {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return }
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: fileURL.path),
              let fileSize = attributes[.size] as? UInt64,
              fileSize > maxFileSize
        else { return }
        let directory = fileURL.deletingLastPathComponent()
        for index in stride(from: maxBackupCount - 1, through: 1, by: -1) {
            let from = directory.appendingPathComponent("tapmouse.log.\(index)")
            let to = directory.appendingPathComponent("tapmouse.log.\(index + 1)")
            if FileManager.default.fileExists(atPath: from.path) {
                try? FileManager.default.moveItem(at: from, to: to)
            }
        }
        let firstBackup = directory.appendingPathComponent("tapmouse.log.1")
        do {
            try FileManager.default.moveItem(at: fileURL, to: firstBackup)
        } catch {
            fputs("[TapMouse] Could not rotate log: \(error)\n", stderr)
        }
        for index in (maxBackupCount + 1) ... (maxBackupCount + 2) {
            let extra = directory.appendingPathComponent("tapmouse.log.\(index)")
            try? FileManager.default.removeItem(at: extra)
        }
    }
}
