import AppKit
import os.log

// MARK: - Workspace abstraction

/// Abstraction over a running application object, enabling test injection.
@MainActor
protocol RunningApplicationProtocol: AnyObject {
    var processIdentifier: pid_t { get }
    var bundleIdentifier: String? { get }
    var localizedName: String? { get }
    var isTerminated: Bool { get }
    @discardableResult
    func terminate() -> Bool
    @discardableResult
    func forceTerminate() -> Bool
}

extension NSRunningApplication: RunningApplicationProtocol {}

/// Abstraction over NSWorkspace for the music-blocker use-case, enabling test injection.
@MainActor
protocol WorkspaceProtocol: AnyObject {
    var notificationCenter: NotificationCenter { get }
    var runningApplications: [any RunningApplicationProtocol] { get }
    func openApplication(
        at applicationURL: URL,
        configuration: NSWorkspace.OpenConfiguration,
        completionHandler: (@Sendable (NSRunningApplication?, Error?) -> Void)?
    )
    @discardableResult
    func open(_ url: URL) -> Bool
}

/// Concrete adapter that wraps `NSWorkspace.shared` and satisfies `WorkspaceProtocol`.
final class LiveWorkspace: WorkspaceProtocol {
    static let shared = LiveWorkspace()
    private let ws = NSWorkspace.shared

    var notificationCenter: NotificationCenter {
        ws.notificationCenter
    }

    var runningApplications: [any RunningApplicationProtocol] {
        ws.runningApplications
    }

    func openApplication(
        at applicationURL: URL,
        configuration: NSWorkspace.OpenConfiguration,
        completionHandler: (@Sendable (NSRunningApplication?, Error?) -> Void)?
    ) {
        ws.openApplication(at: applicationURL, configuration: configuration, completionHandler: completionHandler)
    }

    @discardableResult
    func open(_ url: URL) -> Bool {
        ws.open(url)
    }
}

/// Watches for Apple Music/iTunes launches and terminates them automatically.
/// Optionally launches a replacement app or opens a website.
/// Monitors media Play key presses to intercept music playback attempts.
/// Uses 2-stage termination: graceful first (polled for up to the grace delay), then force-terminate.
@MainActor
final class MusicBlockerService {
    /// Events emitted by the blocker service for status updates.
    enum Event {
        case ready
        case blocked(String)
        case failed(String)

        var message: String {
            switch self {
            case .ready:
                "Đang theo dõi Apple Music và iTunes"
            case let .blocked(applicationName):
                "Đã chặn \(applicationName)"
            case let .failed(message):
                message
            }
        }

        var isError: Bool {
            if case .failed = self {
                return true
            }
            return false
        }
    }

    var onEvent: ((Event) -> Void)?

    private let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "com.elegracer.monitor-z",
        category: "music-blocker"
    )
    private let workspace: WorkspaceProtocol
    private let playKeyMonitor: PlayKeyMonitoring
    /// Nanoseconds between graceful and force termination attempts. Injectable for testing.
    private let graceDelayNanoseconds: Int
    private var isEnabled = false
    private var replacement: MusicReplacement?
    private var isObservingLaunches = false
    private var pendingProcessIdentifiers: Set<pid_t> = []
    /// In-flight 2-stage termination tasks, keyed by process id. Cancelled by setEnabled(false)/cleanup().
    private var blockTasks: [pid_t: Task<Void, Never>] = [:]
    private var lastReplacementLaunchDate = Date.distantPast

    init(
        workspace: WorkspaceProtocol = LiveWorkspace.shared,
        playKeyMonitor: PlayKeyMonitoring? = nil,
        graceDelayNanoseconds: Int = 3_000_000_000
    ) {
        self.workspace = workspace
        self.playKeyMonitor = playKeyMonitor ?? MediaPlayKeyMonitor()
        self.graceDelayNanoseconds = max(0, graceDelayNanoseconds)
        self.playKeyMonitor.onPlayPressed = { [weak self] in
            Task { @MainActor in self?.handlePlayKeyPress() }
        }
    }

    /// Sets whether the music blocker is enabled or not.
    func setEnabled(_ newValue: Bool) {
        isEnabled = newValue
        updateObserverState()

        guard newValue else {
            playKeyMonitor.stop()
            cancelPendingBlocks()
            return
        }

        guard playKeyMonitor.start() else {
            onEvent?(.failed("Không thể theo dõi phím Play của media."))
            return
        }
        onEvent?(.ready)
        blockRunningMusicApplications()
    }

    func updateReplacement(_ value: String) {
        do {
            replacement = try MusicReplacement.parse(value)
        } catch {
            replacement = nil
            onEvent?(.failed(error.localizedDescription))
        }
    }

    private func updateObserverState() {
        let notificationCenter = workspace.notificationCenter
        if isEnabled, !isObservingLaunches {
            notificationCenter.addObserver(
                self,
                selector: #selector(applicationDidLaunch(_:)),
                name: NSWorkspace.didLaunchApplicationNotification,
                object: nil
            )
            isObservingLaunches = true
            logger.info("Music Blocker started observing launches")
        } else if !isEnabled, isObservingLaunches {
            notificationCenter.removeObserver(
                self,
                name: NSWorkspace.didLaunchApplicationNotification,
                object: nil
            )
            isObservingLaunches = false
            logger.info("Music Blocker stopped observing launches")
        }
    }

    @objc private func applicationDidLaunch(_ notification: Notification) {
        guard isEnabled,
              let application = notification
                  .userInfo?[NSWorkspace.applicationUserInfoKey] as? (any RunningApplicationProtocol),
              isBlockedApplication(application)
        else {
            return
        }

        block(application)
    }

    private func blockRunningMusicApplications() {
        workspace.runningApplications
            .filter { isBlockedApplication($0) }
            .forEach { block($0) }
    }

    private func handlePlayKeyPress() {
        guard isEnabled else { return }
        logger.info("Media Play key detected")
        launchReplacementIfNeeded()
        blockRunningMusicApplications()
    }

    /// Blocks the specified application using a 2-stage termination flow:
    /// Graceful termination first, followed by a forced termination if the grace delay elapses.
    private func block(_ application: any RunningApplicationProtocol) {
        let processIdentifier = application.processIdentifier
        guard !application.isTerminated,
              pendingProcessIdentifiers.insert(processIdentifier).inserted
        else {
            return
        }

        let applicationName = application.localizedName ?? "Music"
        let delayNanos = graceDelayNanoseconds
        logger.info("Requesting termination for blocked application")
        _ = application.terminate()

        // Handle stored in `blockTasks` so setEnabled(false)/cleanup() can cancel the grace-period waits.
        blockTasks[processIdentifier] = Task { @MainActor [weak self] in
            do {
                // Poll instead of one fixed sleep: a slow graceful quit gets the full grace
                // window before force-kill (and the failure report / replacement launch that
                // follows it), while a fast exit proceeds immediately.
                try await Self.waitForTermination(application, timeoutNanoseconds: delayNanos)
                guard let self else { return }
                if !application.isTerminated {
                    logger.warning("Blocked application did not terminate gracefully; forcing termination")
                    _ = application.forceTerminate()
                }

                try await Self.waitForTermination(application, timeoutNanoseconds: delayNanos)
                finishBlock(
                    processIdentifier: processIdentifier,
                    application: application,
                    applicationName: applicationName
                )
            } catch is CancellationError {
                // Cancelled by setEnabled(false)/cleanup(): a normal exit, no event, no error.
                self?.logger.info("Pending block cancelled")
            } catch {
                self?.logger.error("Block task failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    /// Waits up to `timeoutNanoseconds` for termination, polling in short slices and returning as
    /// soon as the application is gone. Throws `CancellationError` when the block task is cancelled.
    @MainActor
    private static func waitForTermination(
        _ application: any RunningApplicationProtocol,
        timeoutNanoseconds: Int
    ) async throws {
        guard timeoutNanoseconds > 0 else { return }
        var waited: Int = 0
        while !application.isTerminated, waited < timeoutNanoseconds {
            let slice = min(100_000_000, timeoutNanoseconds - waited)
            try await Task.sleep(nanoseconds: UInt64(slice))
            waited += slice
        }
    }

    /// Completes one block attempt: clears bookkeeping, then reports the outcome and launches the replacement.
    private func finishBlock(
        processIdentifier: pid_t,
        application: any RunningApplicationProtocol,
        applicationName: String
    ) {
        blockTasks.removeValue(forKey: processIdentifier)
        pendingProcessIdentifiers.remove(processIdentifier)

        guard application.isTerminated else {
            onEvent?(.failed("Không thể đóng \(applicationName)."))
            return
        }

        guard isEnabled else { return }
        onEvent?(.blocked(applicationName))
        launchReplacementIfNeeded()
    }

    /// Cancels every in-flight block task and forgets pending identifiers.
    private func cancelPendingBlocks() {
        let tasks = blockTasks
        blockTasks.removeAll()
        pendingProcessIdentifiers.removeAll()
        for task in tasks.values {
            task.cancel()
        }
    }

    private func isBlockedApplication(_ application: any RunningApplicationProtocol) -> Bool {
        MusicReplacement.blockedBundleIdentifiers.contains(application.bundleIdentifier ?? "")
    }

    private func launchReplacementIfNeeded() {
        guard let replacement else { return }

        let now = Date()
        guard now.timeIntervalSince(lastReplacementLaunchDate) >= 2 else { return }
        lastReplacementLaunchDate = now

        // Validate replacement URL is still accessible (existence + bundle identity check; unsigned apps are allowed)
        switch replacement.kind {
        case .application:
            // Verify the .app directory exists and has a readable bundle identifier
            let resolvedURL = replacement.url.resolvingSymlinksInPath()
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: resolvedURL.path, isDirectory: &isDir),
                  isDir.boolValue,
                  resolvedURL.pathExtension.lowercased() == "app",
                  Bundle(url: resolvedURL)?.bundleIdentifier != nil
            else {
                onEvent?(.failed("Không tìm thấy ứng dụng thay thế hoặc gói ứng dụng không hợp lệ."))
                return
            }
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.activates = true
            workspace.openApplication(at: resolvedURL, configuration: configuration) { [weak self] _, error in
                Task { @MainActor in
                    self?.handleLaunchCompletion(error)
                }
            }
        case .website:
            guard workspace.open(replacement.url) else {
                onEvent?(.failed("Không thể mở URL thay thế."))
                return
            }
        }
    }

    private func handleLaunchCompletion(_ error: Error?) {
        guard let error else { return }
        logger.error("Could not open replacement application: \(error.localizedDescription, privacy: .public)")
        // Reset launch date so a retry is allowed immediately after a failed launch.
        lastReplacementLaunchDate = .distantPast
        onEvent?(.failed("Không thể mở ứng dụng thay thế."))
    }

    func cleanup() {
        teardown()
    }

    isolated deinit {
        // Runs on MainActor (hops there if the last release happens elsewhere).
        teardown()
    }

    /// Shared teardown for cleanup()/deinit: stop observing, cancel pending blocks, stop the key monitor.
    private func teardown() {
        if isObservingLaunches {
            workspace.notificationCenter.removeObserver(self)
            isObservingLaunches = false
        }
        isEnabled = false
        cancelPendingBlocks()
        playKeyMonitor.stop()
        onEvent = nil
    }
}
