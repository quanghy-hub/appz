import AppKit
import AppzFoundation
import Foundation
import TapMouseCore

class ActionRunner: ActionContext {
    private static let stateLock = NSLock()
    // Guarded by stateLock (only accessed through the accessors below).
    private nonisolated(unsafe) static var _lastExternalApp: NSRunningApplication?
    private nonisolated(unsafe) static var _lastLoggedExternalAppKey: String?

    private static var lastExternalApp: NSRunningApplication? {
        get { stateLock.lock(); defer { stateLock.unlock() }; return _lastExternalApp }
        set { stateLock.lock(); defer { stateLock.unlock() }; _lastExternalApp = newValue }
    }

    private static var lastLoggedExternalAppKey: String? {
        get { stateLock.lock(); defer { stateLock.unlock() }; return _lastLoggedExternalAppKey }
        set { stateLock.lock(); defer { stateLock.unlock() }; _lastLoggedExternalAppKey = newValue }
    }

    private static let frontAppTracker = AppzFrontmostAppTracker()

    private static let eventSourceTagValue = TapMouseConstants.eventSourceTag

    private var storedMouseScrollSettings = MouseScrollSettings.default

    var eventSourceTag: Int64 {
        Self.eventSourceTagValue
    }

    var mouseScrollSettings: MouseScrollSettings {
        storedMouseScrollSettings
    }

    @MainActor
    static func startTrackingFrontApp() {
        // start() gỡ observer cũ trước nên gọi lại (ví dụ sau khi reload config) không đăng ký trùng.
        frontAppTracker.onChange = nil
        frontAppTracker.start()
        if let frontmost = frontAppTracker.lastExternalApp {
            lastExternalApp = frontmost
            logRememberedFrontAppIfChanged(frontmost, prefix: "ActionRunner initial front app")
        }
        frontAppTracker.onChange = { app in
            lastExternalApp = app
            logRememberedFrontAppIfChanged(app)
        }
    }

    private static func logRememberedFrontAppIfChanged(_ app: NSRunningApplication, prefix: String = "ActionRunner remembered front app") {
        let key = "\(app.bundleIdentifier ?? "no-bundle-id"):\(app.processIdentifier)"
        guard key != lastLoggedExternalAppKey else {
            return
        }
        lastLoggedExternalAppKey = key
        let message = "\(prefix): \(describe(app))"
        tapMouseLog(message)
    }

    func updateMouseScrollSettings(_ settings: MouseScrollSettings) {
        storedMouseScrollSettings = settings
    }

    func run(_ action: UserAction) {
        log("ActionRunner received action: \(action.displayString())")
        if let executable = action.executable() {
            if executable.execute(with: self) {
                return
            }
        }

        log("ActionRunner skipped action without executor or shortcut: \(action.displayString())")
    }

    func run(_ shortcut: KeyboardShortcut) {
        runShortcut(shortcut)
    }

    func log(_ message: String) {
        tapMouseLog(message)
    }

    @discardableResult
    func activateLastExternalAppIfTapMouseIsFrontmost(reason: String) -> NSRunningApplication? {
        let frontmostBeforeActivation = NSWorkspace.shared.frontmostApplication
        if let frontmost = frontmostBeforeActivation,
           frontmost.bundleIdentifier == Bundle.main.bundleIdentifier,
           let target = rememberedExternalApplication()
        {
            log("ActionRunner activating \(Self.describe(target)) \(reason)")
            target.activate()
            Thread.sleep(forTimeInterval: 0.025)
        }
        return NSWorkspace.shared.frontmostApplication
    }

    func rememberedExternalApplication() -> NSRunningApplication? {
        guard let target = Self.lastExternalApp, !target.isTerminated else {
            return nil
        }
        return target
    }

    func describeApplication(_ app: NSRunningApplication?) -> String {
        Self.describe(app)
    }

    private static func describe(_ app: NSRunningApplication?) -> String {
        guard let app else {
            return "none"
        }

        let name = app.localizedName ?? "unknown"
        let bundleID = app.bundleIdentifier ?? "no-bundle-id"
        return "\(name) (\(bundleID), pid=\(app.processIdentifier))"
    }
}
