import AppzFoundation
import Foundation
import Testing

// MARK: - Test doubles

/// Fake permission checker: records preflight/request calls and never touches a real TCC API.
final class FakeMonitorPermissionChecker: MonitorPermissionChecking, @unchecked Sendable {
    private let lock = NSLock()
    private var statuses: [MonitorPermission: MonitorPermissionStatus]
    private var preflightCalls: [MonitorPermission] = []
    private var requestCalls: [MonitorPermission] = []
    /// Optional override for what the OS "returns" from a request.
    var requestHandler: ((MonitorPermission) -> MonitorPermissionStatus)?

    init(statuses: [MonitorPermission: MonitorPermissionStatus] = [:]) {
        self.statuses = statuses
    }

    func setStatus(_ status: MonitorPermissionStatus, for permission: MonitorPermission) {
        lock.lock()
        defer { lock.unlock() }
        statuses[permission] = status
    }

    func status(for permission: MonitorPermission) -> MonitorPermissionStatus {
        lock.lock()
        defer { lock.unlock() }
        return statuses[permission] ?? .unknown
    }

    var preflightCallsSnapshot: [MonitorPermission] {
        lock.lock()
        defer { lock.unlock() }
        return preflightCalls
    }

    var requestCallsSnapshot: [MonitorPermission] {
        lock.lock()
        defer { lock.unlock() }
        return requestCalls
    }

    func preflight(_ permission: MonitorPermission) -> MonitorPermissionStatus {
        lock.lock()
        preflightCalls.append(permission)
        let status = statuses[permission] ?? .unknown
        lock.unlock()
        return status
    }

    func request(_ permission: MonitorPermission) -> MonitorPermissionStatus {
        lock.lock()
        requestCalls.append(permission)
        let handler = requestHandler
        lock.unlock()

        let result = handler?(permission) ?? status(for: permission)
        setStatus(result, for: permission)
        return result
    }
}

/// Records System Settings deep links instead of launching the real app.
@MainActor
final class SpySystemSettingsOpener: SystemSettingsOpening {
    private(set) var openedURLs: [URL] = []

    func open(_ url: URL) {
        openedURLs.append(url)
    }

    func reset() {
        openedURLs.removeAll()
    }
}

@MainActor
final class OpenRecorder {
    var didOpen = false
}

/// Minimal audio catalog spy for the browser-tab degradation test.
actor SpyAudioCatalog: AudioSessionProviding {
    private let items: [AudioMixerItem]
    private var setVolumeCallCount = 0

    init(items: [AudioMixerItem]) {
        self.items = items
    }

    func loadItems() async -> [AudioMixerItem] {
        items
    }

    func setVolume(_: Double, for _: AudioMixerItem) async {
        setVolumeCallCount += 1
    }

    func stop() async {}

    func calls() -> Int {
        setVolumeCallCount
    }
}

// MARK: - Tests

@Suite("PermissionManager Tests")
@MainActor
struct PermissionManagerTests {
    private struct Fixture {
        let manager: PermissionManager
        let checker: FakeMonitorPermissionChecker
        let opener: SpySystemSettingsOpener
    }

    private func makeManager(statuses: [MonitorPermission: MonitorPermissionStatus]) -> Fixture {
        let checker = FakeMonitorPermissionChecker(statuses: statuses)
        let opener = SpySystemSettingsOpener()
        let manager = PermissionManager(checker: checker, settingsOpener: opener)
        return Fixture(manager: manager, checker: checker, opener: opener)
    }

    @Test("Launch preflights every permission without prompting or opening System Settings")
    func launchPreflightIsPassive() {
        let fixture = makeManager(statuses: [
            .accessibility: .denied,
            .appleEvents: .notDetermined,
            .audioCapture: .denied
        ])
        let manager = fixture.manager
        defer { manager.stopMonitoring() }

        #expect(fixture.checker.requestCallsSnapshot.isEmpty, "Preflight must never request a permission")
        #expect(fixture.opener.openedURLs.isEmpty, "Preflight must never open System Settings")
        #expect(Set(fixture.checker.preflightCallsSnapshot) == Set(MonitorPermission.allCases))
        #expect(manager.status(for: .accessibility) == .denied)
        #expect(manager.status(for: .appleEvents) == .notDetermined)
        #expect(manager.missingRequired == [.accessibility])
    }

    @Test("One user action sends exactly one OS request; a second action sends one more")
    func oneRequestPerUserAction() {
        let fixture = makeManager(statuses: [
            .accessibility: .denied,
            .appleEvents: .granted,
            .audioCapture: .granted
        ])
        let manager = fixture.manager
        defer { manager.stopMonitoring() }
        fixture.checker.requestHandler = { _ in .denied }

        manager.request(.accessibility)
        #expect(fixture.checker.requestCallsSnapshot == [.accessibility])
        #expect(fixture.opener.openedURLs.isEmpty, "Requesting must not leave the app for System Settings")

        manager.request(.accessibility)
        #expect(fixture.checker.requestCallsSnapshot == [.accessibility, .accessibility])
        #expect(fixture.opener.openedURLs.isEmpty)
    }

    @Test("An already granted permission is never requested")
    func grantedPermissionIsNotRequested() {
        let fixture = makeManager(statuses: [
            .accessibility: .granted,
            .appleEvents: .granted,
            .audioCapture: .granted
        ])
        let manager = fixture.manager
        defer { manager.stopMonitoring() }

        manager.request(.appleEvents)
        #expect(fixture.checker.requestCallsSnapshot.isEmpty)
        #expect(fixture.opener.openedURLs.isEmpty)
    }

    @Test("Accessibility transition to granted invokes the callback exactly once")
    func accessibilityTransitionCallback() {
        let fixture = makeManager(statuses: [
            .accessibility: .denied,
            .appleEvents: .unknown,
            .audioCapture: .unknown
        ])
        let manager = fixture.manager
        let checker = fixture.checker
        defer { manager.stopMonitoring() }

        var callbackCount = 0
        manager.onAccessibilityGranted = { callbackCount += 1 }

        checker.setStatus(.granted, for: .accessibility)
        manager.recheck()
        manager.recheck()

        #expect(callbackCount == 1, "Callback must fire on the transition, not on every poll")
        #expect(manager.isAccessibilityGranted)
    }

    @Test("Browser audio seam is disabled for denied/pending Apple Events and enabled otherwise")
    func browserAudioAvailabilitySeam() {
        let fixture = makeManager(statuses: [
            .accessibility: .granted,
            .appleEvents: .unknown,
            .audioCapture: .granted
        ])
        let manager = fixture.manager
        let checker = fixture.checker
        defer { manager.stopMonitoring() }

        let cases: [(MonitorPermissionStatus, Bool)] = [
            (.granted, true),
            (.unknown, true),
            (.notDetermined, false),
            (.denied, false)
        ]
        for (status, expected) in cases {
            checker.setStatus(status, for: .appleEvents)
            manager.recheck()
            #expect(manager.isBrowserAudioAvailable == expected, "Unexpected seam value for \(status)")
        }

        checker.setStatus(.denied, for: .appleEvents)
        manager.recheck()
        #expect(manager.browserAudioDegradedReason != nil)
    }

    @Test("Process-audio degradation follows the System Audio Recording status")
    func processAudioDegradation() {
        let fixture = makeManager(statuses: [
            .accessibility: .granted,
            .appleEvents: .granted,
            .audioCapture: .denied
        ])
        let manager = fixture.manager
        let checker = fixture.checker
        defer { manager.stopMonitoring() }

        #expect(!manager.isProcessAudioAvailable)
        #expect(manager.processAudioDegradedReason != nil)

        checker.setStatus(.granted, for: .audioCapture)
        manager.recheck()
        #expect(manager.isProcessAudioAvailable)
        #expect(manager.processAudioDegradedReason == nil)
    }

    @Test("Every permission has a why, a degradation message, and a privacy-pane deep link")
    func permissionMatrixIsComplete() {
        #expect(MonitorPermission.allCases.filter(\.isRequired) == [.accessibility])

        for permission in MonitorPermission.allCases {
            #expect(!permission.title.isEmpty)
            #expect(!permission.explanation.isEmpty)
            #expect(!permission.degradedExplanation.isEmpty)
            #expect(permission.settingsURL.absoluteString.hasPrefix("x-apple.systempreferences:"))
            #expect(permission.settingsURL.absoluteString.contains("Privacy_"))
        }

        #expect(MonitorPermission.accessibility.settingsURL == SystemSettingsURLs.accessibility)
        #expect(MonitorPermission.appleEvents.settingsURL == SystemSettingsURLs.automation)
        #expect(MonitorPermission.audioCapture.settingsURL == SystemSettingsURLs.screenCapture)
        #expect(MonitorPermission.appleEvents.usageDescriptionKey == "NSAppleEventsUsageDescription")
        #expect(MonitorPermission.audioCapture.usageDescriptionKey == "NSAudioCaptureUsageDescription")
    }

    @Test("Open System Settings is one explicit deep-link action per permission")
    func openSettingsUsesExactDeepLinks() {
        let fixture = makeManager(statuses: [
            .accessibility: .denied,
            .appleEvents: .denied,
            .audioCapture: .denied
        ])
        let manager = fixture.manager
        let opener = fixture.opener
        defer { manager.stopMonitoring() }
        #expect(opener.openedURLs.isEmpty)

        for permission in MonitorPermission.allCases {
            opener.reset()
            manager.openSettings(for: permission)
            #expect(opener.openedURLs == [permission.settingsURL])
        }
    }

    @Test("Live System Settings opener is inert while tests run")
    func liveOpenerIsInertInTests() {
        let recorder = OpenRecorder()
        let opener = LiveSystemSettingsOpener(
            isRunningTests: { true },
            openURL: { _ in recorder.didOpen = true }
        )

        opener.open(MonitorPermission.accessibility.settingsURL)
        #expect(!recorder.didOpen, "Tests must never launch System Settings")
    }

    @Test("Apple Events aggregation prefers denied, then pending, then granted")
    func appleEventsAggregation() {
        #expect(SystemMonitorPermissionChecker.aggregate([]) == .unknown)
        #expect(SystemMonitorPermissionChecker.aggregate([.granted, .unknown]) == .granted)
        #expect(SystemMonitorPermissionChecker.aggregate([.granted, .notDetermined]) == .notDetermined)
        #expect(SystemMonitorPermissionChecker.aggregate([.granted, .denied]) == .denied)
        #expect(SystemMonitorPermissionChecker.aggregate([.unknown, .unknown]) == .unknown)
    }

    @Test("Browser-tab volume writes are dropped when Apple Events are unavailable")
    func browserTabVolumeIsDroppedWhenUnavailable() async {
        let item = AudioMixerItem(
            id: "Safari:window:0:tab:0",
            kind: .browserTab,
            processID: 42,
            bundleIdentifier: "com.apple.Safari",
            title: "Safari",
            subtitle: "Safari window 0, tab 0",
            isAudible: true,
            canSetVolume: true,
            volume: 1,
            maxVolume: 1,
            audioObjectIDs: []
        )
        let catalog = SpyAudioCatalog(items: [item])
        let viewModel = AudioMixerViewModel(audioSessionCatalog: catalog, commitDebounceNanoseconds: 0)

        viewModel.refreshAudioMixer()
        let loaded = await TestHelpers.eventually { await MainActor.run { viewModel.audioMixerItems.count == 1 } }
        #expect(loaded)

        viewModel.setBrowserAudioAvailable(false)
        viewModel.setAudioVolume(0.5, for: item.id, commitImmediately: true)

        #expect(await catalog.calls() == 0, "No AppleScript/volume commit may happen while unavailable")
        #expect(viewModel.audioMixerItems.first?.volume == 1, "A blocked tick must not update the UI optimistically")

        viewModel.setBrowserAudioAvailable(true)
        viewModel.setAudioVolume(0.4, for: item.id, commitImmediately: true)
        let committed = await TestHelpers.eventually { await catalog.calls() == 1 }
        #expect(committed)
        #expect(viewModel.audioMixerItems.first?.volume == 0.4)
    }
}
