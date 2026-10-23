import AppKit
import Foundation
import TapMouseCore

class ActionRunner: ActionContext {
    private static let stateLock = NSLock()
    private static var _lastExternalApp: NSRunningApplication?
    private static var _lastLoggedExternalAppKey: String?
    private static var _workspaceObserver: Any?

    private static var lastExternalApp: NSRunningApplication? {
        get { stateLock.lock(); defer { stateLock.unlock() }; return _lastExternalApp }
        set { stateLock.lock(); defer { stateLock.unlock() }; _lastExternalApp = newValue }
    }

    private static var lastLoggedExternalAppKey: String? {
        get { stateLock.lock(); defer { stateLock.unlock() }; return _lastLoggedExternalAppKey }
        set { stateLock.lock(); defer { stateLock.unlock() }; _lastLoggedExternalAppKey = newValue }
    }

    private static var workspaceObserver: Any? {
        get { stateLock.lock(); defer { stateLock.unlock() }; return _workspaceObserver }
        set { stateLock.lock(); defer { stateLock.unlock() }; _workspaceObserver = newValue }
    }

    private static let eventSourceTagValue = TapMouseConstants.eventSourceTag

    private var storedMouseScrollSettings = MouseScrollSettings.default

    var eventSourceTag: Int64 {
        Self.eventSourceTagValue
    }

    var mouseScrollSettings: MouseScrollSettings {
        storedMouseScrollSettings
    }

    static func startTrackingFrontApp() {
        // Guard against double-registration: if the observer already exists, remove it first
        // so that calling this method more than once (e.g. after a config reload) does not
        // silently accumulate duplicate observers.
        if let existing = workspaceObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(existing)
            workspaceObserver = nil
        }

        workspaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { notification in
            if let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
               app.bundleIdentifier != Bundle.main.bundleIdentifier
            {
                lastExternalApp = app
                logRememberedFrontAppIfChanged(app)
            }
        }

        if let frontmost = NSWorkspace.shared.frontmostApplication,
           frontmost.bundleIdentifier != Bundle.main.bundleIdentifier
        {
            lastExternalApp = frontmost
            logRememberedFrontAppIfChanged(frontmost, prefix: "ActionRunner initial front app")
        }
    }

    private static func logRememberedFrontAppIfChanged(_ app: NSRunningApplication, prefix: String = "ActionRunner remembered front app") {
        let key = "\(app.bundleIdentifier ?? "no-bundle-id"):\(app.processIdentifier)"
        guard key != lastLoggedExternalAppKey else {
            return
        }
        lastLoggedExternalAppKey = key
        let message = "\(prefix): \(describe(app))"
        NSLog("[TapMouse] %@", message)
        fputs("[TapMouse] \(message)\n", stderr)
        TapMouseFileLog.shared.write(message)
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
        NSLog("[TapMouse] %@", message)
        fputs("[TapMouse] \(message)\n", stderr)
        TapMouseFileLog.shared.write(message)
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
