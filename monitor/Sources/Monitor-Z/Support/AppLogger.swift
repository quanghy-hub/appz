import AppzFoundation
import Foundation
import os.log

/// Centralized logger using AppzFoundation.AppLogger with consistent subsystem identifier.
let logger = AppLogger.make(
    category: "monitor-z",
    subsystem: Bundle.main.bundleIdentifier ?? "com.elegracer.monitor-z"
)
