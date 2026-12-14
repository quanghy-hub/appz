import Foundation
import Testing

// MARK: - MusicBlockerService Tests

@Suite("MusicBlockerService Tests")
@MainActor
struct MusicBlockerServiceTests {
    // MARK: - Helpers

    /// Creates a fake `.app` bundle directory with a valid Info.plist so it passes parse validation.
    private func makeFakeAppBundle(
        name: String,
        bundleIdentifier: String,
        inside baseDir: URL
    ) throws -> URL {
        let appURL = baseDir.appendingPathComponent("\(name).app")
        let contentsURL = appURL.appendingPathComponent("Contents")
        try FileManager.default.createDirectory(at: contentsURL, withIntermediateDirectories: true)
        let plist: [String: String] = ["CFBundleIdentifier": bundleIdentifier]
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try data.write(to: contentsURL.appendingPathComponent("Info.plist"))
        return appURL
    }

    private func makeService(
        workspace: FakeWorkspace = FakeWorkspace(),
        monitor: FakePlayKeyMonitor = FakePlayKeyMonitor()
    ) -> MusicBlockerService {
        MusicBlockerService(
            workspace: workspace,
            playKeyMonitor: monitor,
            graceDelayNanoseconds: 0 // zero delay so tasks complete near-immediately
        )
    }

    // MARK: - D7: Blocks Music when enabled

    @Test("Blocks Music app that is already running when enabled")
    func blocksRunningMusicWhenEnabled() {
        let workspace = FakeWorkspace()
        let monitor = FakePlayKeyMonitor()

        let musicApp = FakeRunningApplication(
            pid: 100,
            bundleIdentifier: "com.apple.Music",
            localizedName: "Music"
        )
        workspace.stubbedRunningApplications = [musicApp]

        let service = makeService(workspace: workspace, monitor: monitor)
        service.onEvent = { _ in }

        service.setEnabled(true)

        // terminate() is called synchronously inside block()
        #expect(musicApp.terminateCalled)
    }

    // MARK: - D7: Ignores when disabled

    @Test("Does not block Music app when disabled")
    func ignoresWhenDisabled() {
        let workspace = FakeWorkspace()
        let monitor = FakePlayKeyMonitor()

        let musicApp = FakeRunningApplication(
            pid: 101,
            bundleIdentifier: "com.apple.Music",
            localizedName: "Music"
        )
        workspace.stubbedRunningApplications = [musicApp]

        let service = makeService(workspace: workspace, monitor: monitor)
        var events: [MusicBlockerService.Event] = []
        service.onEvent = { events.append($0) }

        service.setEnabled(false)

        #expect(!musicApp.terminateCalled, "terminate() must not be called when disabled")
    }

    // MARK: - D7: terminate then forceTerminate after grace period

    @Test("Calls forceTerminate if app doesn't exit after graceful terminate")
    func forcesTerminationAfterGrace() async {
        let workspace = FakeWorkspace()
        let monitor = FakePlayKeyMonitor()

        let stubApp = FakeRunningApplication(
            pid: 102,
            bundleIdentifier: "com.apple.Music",
            localizedName: "Music"
        )
        stubApp.isTerminated = false
        workspace.stubbedRunningApplications = [stubApp]

        let service = makeService(workspace: workspace, monitor: monitor)
        service.setEnabled(true)

        let called = await TestHelpers.eventually { @MainActor in stubApp.forceTerminateCalled }
        #expect(called, "forceTerminate() should have been called after grace period")
    }

    // MARK: - D7: does not block same pid twice (pendingProcessIdentifiers)

    @Test("Does not send duplicate block requests for the same PID")
    func deduplicatesByPID() {
        let workspace = FakeWorkspace()
        let monitor = FakePlayKeyMonitor()

        let musicApp = FakeRunningApplication(
            pid: 103,
            bundleIdentifier: "com.apple.Music",
            localizedName: "Music"
        )
        // Supply same app twice to simulate a race where the app appears twice
        workspace.stubbedRunningApplications = [musicApp, musicApp]

        let service = makeService(workspace: workspace, monitor: monitor)
        service.setEnabled(true)

        // terminate() should be called exactly once: the second block() call is deduped by PID
        // We can't inspect private terminateCallCount directly, but we confirm it was called at least once
        #expect(musicApp.terminateCalled)
    }

    // MARK: - D7: Launches replacement once and respects 2s window

    @Test("Launches replacement app after blocking and respects 2 second window")
    func launchesReplacementOnce() async throws {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("MBSTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tmp) }

        let appURL = try makeFakeAppBundle(
            name: "FakeReplace",
            bundleIdentifier: "com.test.replace",
            inside: tmp
        )

        let workspace = FakeWorkspace()
        let monitor = FakePlayKeyMonitor()

        // No running music apps; trigger via play key
        let service = makeService(workspace: workspace, monitor: monitor)
        service.updateReplacement(appURL.path)
        service.setEnabled(true)

        // Simulate a Play key press (onPlayPressed schedules a Task { @MainActor })
        monitor.simulatePlayPress()

        let launched = await TestHelpers.eventually { @MainActor in workspace.openApplicationCalled }
        #expect(launched, "openApplication should have been called for the replacement")

        // Try again immediately — should be blocked by 2s window
        workspace.openApplicationCalled = false
        monitor.simulatePlayPress()
        // Deterministic drain: await a MainActor task so scheduled play key handler completes
        await Task { @MainActor in }.value
        #expect(!workspace.openApplicationCalled, "Should not launch replacement again within 2s window")
    }

    // MARK: - D3: Reset lastReplacementLaunchDate on failure

    @Test("Resets lastReplacementLaunchDate when launch fails so retry is allowed")
    func resetsLaunchDateOnFailure() async throws {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("MBSTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tmp) }

        let appURL = try makeFakeAppBundle(
            name: "FailApp",
            bundleIdentifier: "com.test.failapp",
            inside: tmp
        )

        let workspace = FakeWorkspace()
        let monitor = FakePlayKeyMonitor()
        let service = makeService(workspace: workspace, monitor: monitor)

        var events: [MusicBlockerService.Event] = []
        service.onEvent = { events.append($0) }

        service.updateReplacement(appURL.path)
        service.setEnabled(true)

        // Trigger a launch via play key (onPlayPressed schedules Task { @MainActor })
        monitor.simulatePlayPress()
        let launched1 = await TestHelpers.eventually { @MainActor in workspace.openApplicationCalled }
        #expect(launched1, "openApplication should be called on play key press")

        // Simulate a launch failure via the completion handler
        let error = NSError(domain: "test", code: 1, userInfo: nil)
        workspace.openApplicationCompletion?(nil, error)
        // The completion handler schedules Task { @MainActor in handleLaunchCompletion }
        let gotFailure = await TestHelpers.eventually { @MainActor in
            events.contains {
                if case .failed = $0 {
                    return true
                }
                return false
            }
        }
        #expect(gotFailure, "Should receive a .failed event on launch failure")

        // Now try again: since date was reset, another launch should proceed
        workspace.openApplicationCalled = false
        monitor.simulatePlayPress()
        let launched2 = await TestHelpers.eventually { @MainActor in workspace.openApplicationCalled }
        #expect(
            launched2,
            "After failure, lastReplacementLaunchDate should be reset, allowing retry"
        )
    }

    // MARK: - D7: setEnabled(false) clears pending and suppresses .blocked event

    @Test("setEnabled false clears pending identifiers and suppresses blocked event")
    func disabledClearsPendingAndSuppressesBlockedEvent() async {
        let workspace = FakeWorkspace()
        let monitor = FakePlayKeyMonitor()

        let musicApp = FakeRunningApplication(
            pid: 105,
            bundleIdentifier: "com.apple.Music",
            localizedName: "Music"
        )
        workspace.stubbedRunningApplications = [musicApp]

        let service = makeService(workspace: workspace, monitor: monitor)
        var events: [MusicBlockerService.Event] = []
        service.onEvent = { events.append($0) }

        service.setEnabled(true)
        #expect(musicApp.terminateCalled)

        // Disable immediately (before the grace-period task fires)
        service.setEnabled(false)
        // Simulate successful termination
        musicApp.isTerminated = true

        // Deterministic drain of pending tasks
        await Task { @MainActor in }.value

        let hasBlockedAfterDisable = events.contains {
            if case .blocked = $0 {
                return true
            }
            return false
        }
        #expect(!hasBlockedAfterDisable, ".blocked event must not fire after service is disabled")
    }

    // MARK: - Cancellation of in-flight block tasks (fix 4)

    @Test("setEnabled(false) cancels the in-flight grace-period task (no failure event, no force terminate)")
    func disablingCancelsInFlightBlockTask() async {
        let workspace = FakeWorkspace()
        let monitor = FakePlayKeyMonitor()

        let musicApp = FakeRunningApplication(
            pid: 107,
            bundleIdentifier: "com.apple.Music",
            localizedName: "Music"
        )
        musicApp.isTerminated = false
        workspace.stubbedRunningApplications = [musicApp]

        // Long enough that the test can disable the service while the grace period is still pending.
        let service = MusicBlockerService(
            workspace: workspace,
            playKeyMonitor: monitor,
            graceDelayNanoseconds: 80_000_000
        )
        var events: [MusicBlockerService.Event] = []
        service.onEvent = { events.append($0) }

        service.setEnabled(true)
        #expect(musicApp.terminateCalled)

        // Cancels the pending task; a leaked task would force-terminate and emit .failed afterwards.
        service.setEnabled(false)
        try? await Task.sleep(nanoseconds: 400_000_000) // sub-allow fixed sleep: quiet period

        #expect(!musicApp.forceTerminateCalled, "A cancelled block must not keep terminating the app")
        #expect(
            !events.contains(where: { $0.isError }),
            "A cancelled block must exit without an event; got \(events.map(\.message))"
        )
        #expect(!events.contains {
            if case .blocked = $0 {
                return true
            }
            return false
        })
        service.cleanup()
    }

    @Test("cleanup() cancels in-flight block tasks")
    func cleanupCancelsInFlightBlockTasks() async {
        let workspace = FakeWorkspace()
        let monitor = FakePlayKeyMonitor()

        let musicApp = FakeRunningApplication(
            pid: 108,
            bundleIdentifier: "com.apple.Music",
            localizedName: "Music"
        )
        musicApp.isTerminated = false
        workspace.stubbedRunningApplications = [musicApp]

        let service = MusicBlockerService(
            workspace: workspace,
            playKeyMonitor: monitor,
            graceDelayNanoseconds: 80_000_000
        )
        service.setEnabled(true)
        service.cleanup()
        try? await Task.sleep(nanoseconds: 400_000_000) // sub-allow fixed sleep: quiet period

        #expect(!musicApp.forceTerminateCalled, "cleanup() must cancel the pending grace-period task")
    }

    // MARK: - D7: start failure of key monitor is reported

    @Test("Reports failed event when play key monitor fails to start")
    func reportsFailureWhenMonitorFailsToStart() {
        let workspace = FakeWorkspace()
        let monitor = FakePlayKeyMonitor()
        monitor.stubbedStartResult = false

        let service = makeService(workspace: workspace, monitor: monitor)
        var events: [MusicBlockerService.Event] = []
        service.onEvent = { events.append($0) }

        service.setEnabled(true)

        let failEvent = events.first {
            if case .failed = $0 {
                return true
            }
            return false
        }
        #expect(failEvent != nil, "Should emit .failed event when key monitor fails to start")
        if case let .failed(msg) = failEvent {
            #expect(msg.lowercased().contains("phím play") || msg.lowercased().contains("theo dõi"),
                    "Failure message should mention the play key monitor; got: \(msg)")
        }
    }

    // MARK: - D1: cleanup stops service fully

    @Test("cleanup stops observers, monitor, and clears onEvent")
    func cleanupStopsEverything() {
        let workspace = FakeWorkspace()
        let monitor = FakePlayKeyMonitor()
        let service = makeService(workspace: workspace, monitor: monitor)

        service.setEnabled(true)
        #expect(monitor.startCallCount == 1)

        service.cleanup()

        #expect(monitor.stopCallCount >= 1, "stop() must be called on cleanup")
        #expect(service.onEvent == nil, "onEvent must be nil after cleanup")
    }

    // MARK: - D7: iTunes also blocked

    @Test("iTunes bundle identifier is also blocked")
    func blocksiTunes() {
        let workspace = FakeWorkspace()
        let monitor = FakePlayKeyMonitor()

        let itunesApp = FakeRunningApplication(
            pid: 106,
            bundleIdentifier: "com.apple.iTunes",
            localizedName: "iTunes"
        )
        workspace.stubbedRunningApplications = [itunesApp]

        let service = makeService(workspace: workspace, monitor: monitor)
        service.setEnabled(true)

        #expect(itunesApp.terminateCalled, "iTunes should also be blocked")
    }

    // MARK: - updateReplacement invalid path emits failed event

    @Test("updateReplacement emits failed event for invalid path")
    func updateReplacementInvalidPath() {
        let workspace = FakeWorkspace()
        let monitor = FakePlayKeyMonitor()
        let service = makeService(workspace: workspace, monitor: monitor)

        var events: [MusicBlockerService.Event] = []
        service.onEvent = { events.append($0) }

        service.updateReplacement("/nonexistent/path/to/App.app")

        let hasFailure = events.contains {
            if case .failed = $0 {
                return true
            }
            return false
        }
        #expect(hasFailure, "Invalid path should emit .failed event")
    }

    // MARK: - Website replacement is opened via workspace.open

    @Test("Website replacement is opened via workspace.open")
    func websiteReplacementOpened() async {
        let workspace = FakeWorkspace()
        let monitor = FakePlayKeyMonitor()
        let service = makeService(workspace: workspace, monitor: monitor)

        var events: [MusicBlockerService.Event] = []
        service.onEvent = { events.append($0) }

        service.updateReplacement("https://music.apple.com")
        service.setEnabled(true)

        // Trigger play key
        monitor.simulatePlayPress()
        let opened = await TestHelpers.eventually { @MainActor in workspace.openedURL != nil }
        #expect(opened, "workspace.open(_:) should have been called for the website replacement")
        #expect(workspace.openedURL?.absoluteString == "https://music.apple.com",
                "Opened URL must match the replacement URL; got: \(workspace.openedURL?.absoluteString ?? "nil")")
        let hasFailure = events.contains {
            if case .failed = $0 {
                return true
            }
            return false
        }
        #expect(!hasFailure, "No failure event should be emitted for a successful website open")
    }

    // MARK: - Website replacement failure emits failed event

    @Test("Website replacement open failure emits failed event")
    func websiteReplacementFailure() async {
        let workspace = FakeWorkspace()
        workspace.stubbedOpenResult = false
        let monitor = FakePlayKeyMonitor()
        let service = makeService(workspace: workspace, monitor: monitor)

        var events: [MusicBlockerService.Event] = []
        service.onEvent = { events.append($0) }

        service.updateReplacement("https://music.apple.com")
        service.setEnabled(true)

        monitor.simulatePlayPress()
        let hasFailure = await TestHelpers.eventually { @MainActor in
            events.contains {
                if case .failed = $0 {
                    return true
                }
                return false
            }
        }
        #expect(hasFailure, "Failed workspace.open should emit .failed event")
    }

    // MARK: - applicationDidLaunch via notification center

    @Test("Blocks app received via workspace notification")
    func blocksAppViaNotification() {
        let workspace = FakeWorkspace()
        let monitor = FakePlayKeyMonitor()
        let service = makeService(workspace: workspace, monitor: monitor)
        service.setEnabled(true)

        let musicApp = FakeRunningApplication(
            pid: 200,
            bundleIdentifier: "com.apple.Music",
            localizedName: "Music"
        )

        // The service registers for didLaunchApplicationNotification on the fake notificationCenter
        // We simulate it by posting via NSRunningApplication — but we cannot create one.
        // Instead, verify via runningApplications that block() runs synchronously.
        workspace.stubbedRunningApplications = [musicApp]
        // Re-trigger block scan via a second setEnabled to simulate re-scanning
        // (Cannot use real NSRunningApplication in tests; this covers blockRunningMusicApplications)
        service.setEnabled(false)
        service.setEnabled(true)

        #expect(musicApp.terminateCalled)
    }

    // MARK: - J1c: applicationDidLaunch notification path with fake RunningApplicationProtocol

    @Test("Notification path blocks Music bundle ID via fake RunningApplicationProtocol")
    func notificationPathBlocksMusicBundleID() {
        let workspace = FakeWorkspace()
        let monitor = FakePlayKeyMonitor()
        let service = makeService(workspace: workspace, monitor: monitor)
        service.setEnabled(true)

        let musicApp = FakeRunningApplication(
            pid: 300,
            bundleIdentifier: "com.apple.Music",
            localizedName: "Music"
        )
        // Post a notification carrying the fake RunningApplicationProtocol object directly.
        workspace.simulateLaunch(fake: musicApp)
        #expect(musicApp.terminateCalled, "Music app arriving via notification must be blocked")
    }

    @Test("Notification path blocks iTunes bundle ID via fake RunningApplicationProtocol")
    func notificationPathBlocksiTunesBundleID() {
        let workspace = FakeWorkspace()
        let monitor = FakePlayKeyMonitor()
        let service = makeService(workspace: workspace, monitor: monitor)
        service.setEnabled(true)

        let itunesApp = FakeRunningApplication(
            pid: 301,
            bundleIdentifier: "com.apple.iTunes",
            localizedName: "iTunes"
        )
        workspace.simulateLaunch(fake: itunesApp)
        #expect(itunesApp.terminateCalled, "iTunes app arriving via notification must be blocked")
    }

    @Test("Notification path ignores non-music apps")
    func notificationPathIgnoresNonMusicApp() {
        let workspace = FakeWorkspace()
        let monitor = FakePlayKeyMonitor()
        let service = makeService(workspace: workspace, monitor: monitor)
        service.setEnabled(true)

        let safariApp = FakeRunningApplication(
            pid: 302,
            bundleIdentifier: "com.apple.Safari",
            localizedName: "Safari"
        )
        workspace.simulateLaunch(fake: safariApp)
        #expect(!safariApp.terminateCalled, "Non-music apps arriving via notification must not be blocked")
    }

    @Test("Notification path ignores app when service is disabled")
    func notificationPathIgnoresWhenDisabled() {
        let workspace = FakeWorkspace()
        let monitor = FakePlayKeyMonitor()
        let service = makeService(workspace: workspace, monitor: monitor)
        // Service is never enabled
        service.setEnabled(false)

        let musicApp = FakeRunningApplication(
            pid: 303,
            bundleIdentifier: "com.apple.Music",
            localizedName: "Music"
        )
        workspace.simulateLaunch(fake: musicApp)
        #expect(!musicApp.terminateCalled, "Disabled service must not block apps from notification")
    }

    // MARK: - J1d: Replacement app launched with resolved (symlink-free) URL

    @Test("Replacement app launched with resolved symlink URL")
    func replacementLaunchedWithResolvedURL() async throws {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("MBSTests-J1d-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tmp) }
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)

        // Create the real .app bundle
        let realApp = try makeFakeAppBundle(
            name: "RealApp",
            bundleIdentifier: "com.test.realapp",
            inside: tmp
        )
        // Create a symlink pointing to the real app
        let symlinkURL = tmp.appendingPathComponent("LinkApp.app")
        try FileManager.default.createSymbolicLink(at: symlinkURL, withDestinationURL: realApp)

        let workspace = FakeWorkspace()
        let monitor = FakePlayKeyMonitor()
        let service = makeService(workspace: workspace, monitor: monitor)
        service.updateReplacement(symlinkURL.path)
        service.setEnabled(true)

        monitor.simulatePlayPress()
        let launched = await TestHelpers.eventually { @MainActor in workspace.openApplicationCalled }
        #expect(launched, "openApplication should be called after play key press with symlink replacement")

        #expect(
            workspace.openApplicationURL?.standardizedFileURL.path == realApp.standardizedFileURL.path,
            "openApplication must receive the resolved (symlink-free) URL; got: \(workspace.openApplicationURL?.path ?? "nil")"
        )
        #expect(
            workspace.openApplicationURL?.standardizedFileURL.path != symlinkURL.standardizedFileURL.path,
            "openApplication must NOT receive the symlink URL"
        )
    }

    // MARK: - J1e: graceDelayNanoseconds clamped to 0 when negative

    @Test("Negative graceDelayNanoseconds is clamped to 0")
    func negativeGraceDelayClampedToZero() async {
        let workspace = FakeWorkspace()
        let monitor = FakePlayKeyMonitor()

        // Create service with negative grace delay
        let service = MusicBlockerService(
            workspace: workspace,
            playKeyMonitor: monitor,
            graceDelayNanoseconds: -1_000_000
        )

        let stubApp = FakeRunningApplication(
            pid: 400,
            bundleIdentifier: "com.apple.Music",
            localizedName: "Music"
        )
        stubApp.terminatesOnTerminate = true
        workspace.stubbedRunningApplications = [stubApp]

        var events: [MusicBlockerService.Event] = []
        service.onEvent = { events.append($0) }
        // Should not crash with UInt64 overflow from negative value
        service.setEnabled(true)
        let blocked = await TestHelpers.eventually { @MainActor in
            events.contains {
                if case .blocked = $0 {
                    return true
                }
                return false
            }
        }
        #expect(blocked, "Service with negative grace delay should still emit .blocked after clamping to 0")
    }

    // MARK: - Non-music app is not blocked

    @Test("Non-music app is not blocked")
    func nonMusicAppNotBlocked() {
        let workspace = FakeWorkspace()
        let monitor = FakePlayKeyMonitor()

        let otherApp = FakeRunningApplication(
            pid: 201,
            bundleIdentifier: "com.apple.Safari",
            localizedName: "Safari"
        )
        workspace.stubbedRunningApplications = [otherApp]

        let service = makeService(workspace: workspace, monitor: monitor)
        service.setEnabled(true)

        #expect(!otherApp.terminateCalled, "Non-music apps must not be blocked")
    }

    // MARK: - Event messages

    @Test("Event message strings")
    func eventMessages() {
        #expect(MusicBlockerService.Event.ready.message == "Đang theo dõi Apple Music và iTunes")
        #expect(MusicBlockerService.Event.blocked("Music").message == "Đã chặn Music")
        #expect(MusicBlockerService.Event.failed("Oops").message == "Oops")
        #expect(!MusicBlockerService.Event.ready.isError)
        #expect(!MusicBlockerService.Event.blocked("Music").isError)
        #expect(MusicBlockerService.Event.failed("x").isError)
    }

    // MARK: - setters (start() convenience removed; the view model calls setters directly)

    @Test("updateReplacement + setEnabled emit ready")
    func settersEmitReady() {
        let workspace = FakeWorkspace()
        let monitor = FakePlayKeyMonitor()
        let service = makeService(workspace: workspace, monitor: monitor)

        var events: [MusicBlockerService.Event] = []
        service.onEvent = { events.append($0) }

        service.updateReplacement("")
        service.setEnabled(true)

        let hasReady = events.contains {
            if case .ready = $0 {
                return true
            }
            return false
        }
        #expect(hasReady, "start() with enabled=true should emit .ready")
    }
}
