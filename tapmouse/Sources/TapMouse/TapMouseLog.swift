import AppzFoundation
import Foundation
import TapMouseCore

private let logger = AppLogger.make(category: "TapMouse")

/// Log chung của app TapMouse: unified log (Console.app), stderr (khi chạy từ terminal) và file log
/// (~/Library/Application Support/TapMouse/tapmouse.log).
func tapMouseLog(_ message: String) {
    logger.notice("[TapMouse] \(message, privacy: .public)")
    fputs("[TapMouse] \(message)\n", stderr)
    TapMouseFileLog.shared.write(message)
}
