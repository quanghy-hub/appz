import AppzFoundation
import Foundation

public final class TapMouseFileLog: @unchecked Sendable {
    public static let shared = TapMouseFileLog()

    private let log: AppzFileLog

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
        log = AppzFileLog(configuration: .init(
            fileURL: fileURL,
            maxFileSize: maxFileSize,
            maxBackupCount: maxBackupCount,
            pathCheckInterval: pathCheckInterval,
            tag: "TapMouse",
            queueLabel: "tapmouse.file-log"
        ))
    }

    public func write(_ message: String) {
        log.write(message)
    }

    /// Chờ các dòng log đang xếp hàng ghi xong (dùng trong test).
    func flush() {
        log.flushSync()
    }
}
