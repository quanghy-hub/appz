import AppKit
import Foundation

// MARK: - FakeRunningApplication

/// A controllable fake for RunningApplicationProtocol used in MusicBlockerService tests.
@MainActor
final class FakeRunningApplication: RunningApplicationProtocol {
    let processIdentifier: pid_t
    let bundleIdentifier: String?
    let localizedName: String?
    var isTerminated: Bool = false

    private(set) var terminateCalled = false
    private(set) var forceTerminateCalled = false

    init(pid: pid_t = 1, bundleIdentifier: String? = nil, localizedName: String? = nil) {
        processIdentifier = pid
        self.bundleIdentifier = bundleIdentifier
        self.localizedName = localizedName
    }

    @discardableResult
    func terminate() -> Bool {
        terminateCalled = true
        return true
    }

    @discardableResult
    func forceTerminate() -> Bool {
        forceTerminateCalled = true
        return true
    }
}

// MARK: - FakeWorkspace

/// A controllable fake for WorkspaceProtocol used in MusicBlockerService tests.
@MainActor
final class FakeWorkspace: WorkspaceProtocol {
    let notificationCenter = NotificationCenter()
    var stubbedRunningApplications: [any RunningApplicationProtocol] = []
    var runningApplications: [any RunningApplicationProtocol] {
        stubbedRunningApplications
    }

    var openApplicationCalled = false
    var openApplicationURL: URL?
    var openApplicationCompletion: (@Sendable (NSRunningApplication?, Error?) -> Void)?
    var stubbedOpenResult: Bool = true

    func openApplication(
        at applicationURL: URL,
        configuration _: NSWorkspace.OpenConfiguration,
        completionHandler: (@Sendable (NSRunningApplication?, Error?) -> Void)?
    ) {
        openApplicationCalled = true
        openApplicationURL = applicationURL
        openApplicationCompletion = completionHandler
    }

    @discardableResult
    func open(_: URL) -> Bool {
        stubbedOpenResult
    }

    /// Simulate an app launch notification for the given app.
    func simulateLaunch(_ app: NSRunningApplication) {
        notificationCenter.post(
            name: NSWorkspace.didLaunchApplicationNotification,
            object: nil,
            userInfo: [NSWorkspace.applicationUserInfoKey: app]
        )
    }
}

// MARK: - FakePlayKeyMonitor

/// A controllable fake for PlayKeyMonitoring used in MusicBlockerService tests.
@MainActor
final class FakePlayKeyMonitor: PlayKeyMonitoring {
    var onPlayPressed: (() -> Void)?
    var stubbedStartResult = true
    private(set) var startCallCount = 0
    private(set) var stopCallCount = 0

    @discardableResult
    func start() -> Bool {
        startCallCount += 1
        return stubbedStartResult
    }

    func stop() {
        stopCallCount += 1
    }

    /// Simulate a Play key press.
    func simulatePlayPress() {
        onPlayPressed?()
    }
}
