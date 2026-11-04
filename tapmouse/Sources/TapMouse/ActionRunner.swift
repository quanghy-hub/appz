import AppKit
import AppzFoundation
import AppzPermissions
import Foundation
import TapMouseCore

enum EventPostTarget: Equatable, Sendable {
    case tap(CGEventTapLocation)
    case pid(pid_t)
}

typealias EventPoster = (CGEvent, EventPostTarget) -> Void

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

    static func defaultEventPoster(event: CGEvent, target: EventPostTarget) {
        switch target {
        case let .tap(tapLocation):
            event.post(tap: tapLocation)
        case let .pid(pid):
            event.postToPid(pid)
        }
    }

    typealias ProcessLauncher = @Sendable (URL, [String], (@Sendable (Process) -> Void)?) throws -> Void
    typealias URLOpener = @Sendable (URL) -> Void
    typealias AppOpener = @Sendable (URL) -> Void

    static func defaultProcessLauncher(
        url: URL,
        arguments: [String],
        terminationHandler: (@Sendable (Process) -> Void)?
    ) throws {
        let process = Process()
        process.executableURL = url
        process.arguments = arguments
        process.terminationHandler = terminationHandler
        try process.run()
    }

    static func defaultURLOpener(url: URL) {
        NSWorkspace.shared.open(url)
    }

    static func defaultAppOpener(url: URL) {
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    let scheduler: any Scheduler
    let eventPoster: EventPoster
    let isAccessibilityTrusted: () -> Bool
    let currentModifierFlags: () -> CGEventFlags
    let processLauncher: ProcessLauncher
    let urlOpener: URLOpener
    let appOpener: AppOpener

    private var storedMouseScrollSettings = MouseScrollSettings.default

    init(
        scheduler: any Scheduler = MainQueueScheduler.shared,
        eventPoster: @escaping EventPoster = ActionRunner.defaultEventPoster,
        isAccessibilityTrusted: @escaping () -> Bool = { MacPermissionType.accessibility.isGranted },
        currentModifierFlags: @escaping () -> CGEventFlags = { CGEventSource.flagsState(.hidSystemState) },
        processLauncher: @escaping ProcessLauncher = ActionRunner.defaultProcessLauncher,
        urlOpener: @escaping URLOpener = ActionRunner.defaultURLOpener,
        appOpener: @escaping AppOpener = ActionRunner.defaultAppOpener
    ) {
        self.scheduler = scheduler
        self.eventPoster = eventPoster
        self.isAccessibilityTrusted = isAccessibilityTrusted
        self.currentModifierFlags = currentModifierFlags
        self.processLauncher = processLauncher
        self.urlOpener = urlOpener
        self.appOpener = appOpener
    }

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
        if let executable = action.executable(), executable.execute(with: self) {
            return
        }

        log("ActionRunner skipped action without executor or shortcut: \(action.displayString())")
    }

    func run(_ shortcut: KeyboardShortcut) {
        runShortcut(shortcut)
    }

    func log(_ message: String) {
        tapMouseLog(message)
    }

    func activateLastExternalAppIfTapMouseIsFrontmost(
        reason: String,
        continuation: @escaping (NSRunningApplication?) -> Void
    ) {
        let frontmostBeforeActivation = NSWorkspace.shared.frontmostApplication
        if let frontmost = frontmostBeforeActivation,
           frontmost.bundleIdentifier == Bundle.main.bundleIdentifier,
           let target = rememberedExternalApplication()
        {
            log("ActionRunner activating \(Self.describe(target)) \(reason)")
            target.activate()
            scheduler.schedule(after: 0.025) { [weak self] in
                continuation(self?.rememberedExternalApplication() ?? NSWorkspace.shared.frontmostApplication)
            }
        } else {
            continuation(frontmostBeforeActivation)
        }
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
