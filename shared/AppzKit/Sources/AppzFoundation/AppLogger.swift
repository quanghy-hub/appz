import Foundation
import os

public enum AppLogger: Sendable {
    public static func make(category: String, subsystem: String? = nil) -> Logger {
        let sub = subsystem ?? Bundle.main.bundleIdentifier ?? "com.appz"
        return Logger(subsystem: sub, category: category)
    }

    public static func `default`(subsystem: String? = nil) -> Logger {
        let sub = subsystem ?? Bundle.main.bundleIdentifier ?? "com.appz"
        return Logger(subsystem: sub, category: "default")
    }
}
