import AppKit
import AppzFoundation
import AppzHotKey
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

    static var lastLoggedExternalAppKey: String? {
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
    typealias ApplicationProvider = @Sendable () -> NSRunningApplication?
    typealias BundleIdentifierProvider = @Sendable () -> String?
    typealias WindowArrangementHandler = @Sendable (WindowArrangement, NSRunningApplication) -> Void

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
    let frontmostApplicationProvider: ApplicationProvider
    let rememberedApplicationProvider: ApplicationProvider?
    let bundleIdentifierProvider: BundleIdentifierProvider
    var onPerformWindowArrangement: WindowArrangementHandler?

    private var storedMouseScrollSettings = MouseScrollSettings.default

    init(
        scheduler: any Scheduler = MainQueueScheduler.shared,
        eventPoster: @escaping EventPoster = ActionRunner.defaultEventPoster,
        isAccessibilityTrusted: @escaping () -> Bool = { MacPermissionType.accessibility.isGranted },
        currentModifierFlags: @escaping () -> CGEventFlags = { CGEventSource.flagsState(.hidSystemState) },
        processLauncher: @escaping ProcessLauncher = ActionRunner.defaultProcessLauncher,
        urlOpener: @escaping URLOpener = ActionRunner.defaultURLOpener,
        appOpener: @escaping AppOpener = ActionRunner.defaultAppOpener,
        frontmostApplicationProvider: @escaping ApplicationProvider = { NSWorkspace.shared.frontmostApplication },
        rememberedApplicationProvider: ApplicationProvider? = nil,
        bundleIdentifierProvider: @escaping BundleIdentifierProvider = { Bundle.main.bundleIdentifier },
        onPerformWindowArrangement: WindowArrangementHandler? = nil
    ) {
        self.scheduler = scheduler
        self.eventPoster = eventPoster
        self.isAccessibilityTrusted = isAccessibilityTrusted
        self.currentModifierFlags = currentModifierFlags
        self.processLauncher = processLauncher
        self.urlOpener = urlOpener
        self.appOpener = appOpener
        self.frontmostApplicationProvider = frontmostApplicationProvider
        self.rememberedApplicationProvider = rememberedApplicationProvider
        self.bundleIdentifierProvider = bundleIdentifierProvider
        self.onPerformWindowArrangement = onPerformWindowArrangement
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

    static func logRememberedFrontAppIfChanged(_ app: NSRunningApplication, prefix: String = "ActionRunner remembered front app") {
        let key = "\(app.bundleIdentifier ?? "no-bundle-id"):\(app.processIdentifier)"
        let shouldLog: Bool = stateLock.withLock {
            if _lastLoggedExternalAppKey == key {
                return false
            }
            _lastLoggedExternalAppKey = key
            return true
        }
        guard shouldLog else {
            return
        }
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

    func run(_ shortcut: AppzShortcut) {
        runShortcut(shortcut)
    }

    func log(_ message: String) {
        tapMouseLog(message)
    }

    func activateLastExternalAppIfTapMouseIsFrontmost(
        reason: String,
        continuation: @escaping (NSRunningApplication?) -> Void
    ) {
        let frontmostBeforeActivation = frontmostApplication()
        if let frontmost = frontmostBeforeActivation,
           frontmost.bundleIdentifier == appBundleIdentifier,
           let target = rememberedExternalApplication()
        {
            log("ActionRunner activating \(Self.describe(target)) \(reason)")
            target.activate()
            scheduler.schedule(after: 0.025) { [weak self] in
                continuation(self?.rememberedExternalApplication() ?? self?.frontmostApplication())
            }
        } else {
            continuation(frontmostBeforeActivation)
        }
    }

    func frontmostApplication() -> NSRunningApplication? {
        frontmostApplicationProvider()
    }

    func rememberedExternalApplication() -> NSRunningApplication? {
        if let provider = rememberedApplicationProvider {
            return provider()
        }
        guard let target = Self.lastExternalApp, !target.isTerminated else {
            return nil
        }
        return target
    }

    var appBundleIdentifier: String? {
        bundleIdentifierProvider()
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
