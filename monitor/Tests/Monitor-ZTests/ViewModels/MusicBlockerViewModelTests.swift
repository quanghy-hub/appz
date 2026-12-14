import Foundation
import Testing

// MARK: - Helpers

/// Creates a fake `.app` bundle directory with a valid Info.plist so it passes parse validation.
@MainActor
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

@MainActor
private func makeService(
    workspace: FakeWorkspace = FakeWorkspace(),
    monitor: FakePlayKeyMonitor = FakePlayKeyMonitor()
) -> MusicBlockerService {
    MusicBlockerService(
        workspace: workspace,
        playKeyMonitor: monitor,
        graceDelayNanoseconds: 0
    )
}

/// A lightweight hook recorder used by MusicBlockerViewModel tests
/// to avoid touching a real PermissionManager / real AX state.
@MainActor
private final class AccessibilityHookRecorder {
    private(set) var registeredCallback: (() -> Void)?

    func hook() -> (@escaping () -> Void) -> Void {
        { [weak self] callback in
            self?.registeredCallback = callback
        }
    }

    func fire() {
        registeredCallback?()
    }
}

// MARK: - Tests (J2f: nested in DefaultsBackedSuites for .serialized execution)

extension DefaultsBackedSuites {
    @Suite("MusicBlockerViewModel Tests")
    @MainActor
    struct MusicBlockerViewModelTests {
        // Keys touched by @AppStorage in MusicBlockerViewModel
        private let enabledKey = "MusicBlockerEnabled"
        private let replacementKey = "MusicBlockerReplacement"
        private let legacyEnabledKey = "XMusicEnabled"
        private let legacyReplacementKey = "XMusicReplacement"

        private func cleanupDefaults() {
            for key in [enabledKey, replacementKey, legacyEnabledKey, legacyReplacementKey] {
                UserDefaults.standard.removeObject(forKey: key)
            }
        }

        // MARK: - I1a(1): event from service updates status and hasError

        // J2g: observe via vm.status (not via service.onEvent which breaks wiring)

        @Test("Service event updates status and hasError")
        func serviceEventUpdatesStatusAndHasError() async {
            cleanupDefaults()
            defer { cleanupDefaults() }

            let workspace = FakeWorkspace()
            let monitor = FakePlayKeyMonitor()
            let service = makeService(workspace: workspace, monitor: monitor)
            let hookRecorder = AccessibilityHookRecorder()

            let vm = MusicBlockerViewModel(
                musicBlockerService: service,
                accessibilityGrantedHook: hookRecorder.hook()
            )

            #expect(vm.status == "Đã tắt")
            #expect(!vm.hasError)

            // J2g: fire via service.onEvent which the vm installed; observe vm.status
            service.onEvent?(.ready)
            await Task.yield()
            await Task.yield()

            let didUpdateStatus = await TestHelpers.eventually(timeout: 1.0) {
                await MainActor.run { vm.status == "Đang theo dõi Apple Music và iTunes" }
            }
            #expect(didUpdateStatus, "status should update when service fires .ready")
            #expect(!vm.hasError)

            service.onEvent?(.failed("Something went wrong"))
            let didSetError = await TestHelpers.eventually(timeout: 1.0) {
                await MainActor.run { vm.hasError }
            }
            #expect(didSetError, "hasError should be true after .failed event")
            #expect(vm.status == "Something went wrong")
        }

        // MARK: - I1a(2): cleanup() stops service and clears accessibility hook

        @Test("cleanup stops service and clears accessibility hook")
        func cleanupStopsServiceAndClearsHook() {
            cleanupDefaults()
            defer { cleanupDefaults() }

            let workspace = FakeWorkspace()
            let monitor = FakePlayKeyMonitor()
            let service = makeService(workspace: workspace, monitor: monitor)
            let hookRecorder = AccessibilityHookRecorder()

            let vm = MusicBlockerViewModel(
                musicBlockerService: service,
                accessibilityGrantedHook: hookRecorder.hook()
            )

            service.setEnabled(true)
            let stopCountBeforeCleanup = monitor.stopCallCount

            vm.cleanup()

            #expect(monitor.stopCallCount > stopCountBeforeCleanup, "stop() must be called on cleanup")
            #expect(service.onEvent == nil, "onEvent must be nil after cleanup (service.cleanup clears it)")
        }

        // MARK: - I1a(3a): saveReplacement with valid app path succeeds

        @Test("saveReplacement with valid .app path returns success and sets replacement")
        func saveReplacementValidApp() throws {
            cleanupDefaults()
            defer { cleanupDefaults() }

            let tmp = FileManager.default.temporaryDirectory
                .appendingPathComponent("VMRepl-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: tmp) }

            let appURL = try makeFakeAppBundle(
                name: "TestApp",
                bundleIdentifier: "com.test.testapp",
                inside: tmp
            )

            let workspace = FakeWorkspace()
            let monitor = FakePlayKeyMonitor()
            let service = makeService(workspace: workspace, monitor: monitor)
            let hookRecorder = AccessibilityHookRecorder()

            let vm = MusicBlockerViewModel(
                musicBlockerService: service,
                accessibilityGrantedHook: hookRecorder.hook()
            )

            let result = vm.saveReplacement(appURL.path)

            switch result {
            case .success:
                break
            case let .failure(err):
                Issue.record("Expected success, got \(err)")
            }
            #expect(!vm.replacement.isEmpty, "replacement should be set to the app path")
            cleanupDefaults()
        }

        // MARK: - I1a(3b): saveReplacement with invalid path returns failure

        @Test("saveReplacement with invalid path returns failure")
        func saveReplacementInvalidPath() {
            cleanupDefaults()
            defer { cleanupDefaults() }

            let workspace = FakeWorkspace()
            let monitor = FakePlayKeyMonitor()
            let service = makeService(workspace: workspace, monitor: monitor)
            let hookRecorder = AccessibilityHookRecorder()

            let vm = MusicBlockerViewModel(
                musicBlockerService: service,
                accessibilityGrantedHook: hookRecorder.hook()
            )

            let result = vm.saveReplacement("/nonexistent/path/Fake.app")

            switch result {
            case .success:
                Issue.record("Expected failure for invalid path")
            case .failure:
                break
            }
            cleanupDefaults()
        }

        // MARK: - I1a(3c): saveReplacement with empty string clears replacement

        @Test("saveReplacement with empty string clears replacement and returns success")
        func saveReplacementEmptyStringClears() {
            cleanupDefaults()
            defer { cleanupDefaults() }

            let workspace = FakeWorkspace()
            let monitor = FakePlayKeyMonitor()
            let service = makeService(workspace: workspace, monitor: monitor)
            let hookRecorder = AccessibilityHookRecorder()

            let vm = MusicBlockerViewModel(
                musicBlockerService: service,
                accessibilityGrantedHook: hookRecorder.hook()
            )

            UserDefaults.standard.set("/some/App.app", forKey: replacementKey)

            let result = vm.saveReplacement("")

            switch result {
            case .success:
                break
            case let .failure(err):
                Issue.record("Expected success, got \(err)")
            }
            #expect(vm.replacement == "", "replacement should be empty after saveReplacement(\"\")")
            cleanupDefaults()
        }

        // MARK: - I1a(4): isEnabled change calls setEnabled on service

        @Test("Setting isEnabled calls setEnabled on service via Task")
        func isEnabledCallsSetEnabledOnService() async {
            cleanupDefaults()
            defer { cleanupDefaults() }

            let workspace = FakeWorkspace()
            let monitor = FakePlayKeyMonitor()
            let service = makeService(workspace: workspace, monitor: monitor)
            let hookRecorder = AccessibilityHookRecorder()

            let vm = MusicBlockerViewModel(
                musicBlockerService: service,
                accessibilityGrantedHook: hookRecorder.hook()
            )

            let startsBefore = monitor.startCallCount
            vm.isEnabled = true
            let started = await TestHelpers.eventually(timeout: 1.0) {
                await MainActor.run { monitor.startCallCount > startsBefore }
            }
            #expect(started, "setEnabled(true) → playKeyMonitor.start() should be called")

            let stopsBefore = monitor.stopCallCount
            vm.isEnabled = false
            let stopped = await TestHelpers.eventually(timeout: 1.0) {
                await MainActor.run { monitor.stopCallCount > stopsBefore }
            }
            #expect(stopped, "setEnabled(false) → playKeyMonitor.stop() should be called")
            cleanupDefaults()
        }

        // MARK: - I1a(4): replacement change calls updateReplacement on service

        @Test("Setting replacement calls updateReplacement on service after debounce")
        func replacementCallsUpdateReplacement() async {
            cleanupDefaults()
            defer { cleanupDefaults() }

            let workspace = FakeWorkspace()
            let monitor = FakePlayKeyMonitor()
            let service = makeService(workspace: workspace, monitor: monitor)
            let hookRecorder = AccessibilityHookRecorder()

            var updateReplacementCallCount = 0
            let vm = MusicBlockerViewModel(
                musicBlockerService: service,
                accessibilityGrantedHook: hookRecorder.hook()
            )
            // J2g: observe via vm.status (the .failed event sets vm.status/hasError)
            // Setting to an invalid path will cause updateReplacement to emit .failed
            vm.replacement = "/not/valid/path"

            // Wait for the 100ms debounce in the didSet Task + hasError/status update
            let updated = await TestHelpers.eventually(timeout: 2.0) {
                await MainActor.run {
                    // updateReplacement on invalid path fires .failed event which sets vm.hasError
                    if vm.hasError {
                        updateReplacementCallCount += 1
                    }
                    return vm.hasError
                }
            }
            #expect(updated, "updateReplacement should be called after debounce when replacement changes")
            cleanupDefaults()
        }

        // MARK: - Accessibility granted hook wires correctly

        @Test("Accessibility granted hook calls setEnabled when isEnabled is true")
        func accessibilityGrantedHookCallsSetEnabled() async {
            cleanupDefaults()
            defer { cleanupDefaults() }

            let workspace = FakeWorkspace()
            let monitor = FakePlayKeyMonitor()
            let service = makeService(workspace: workspace, monitor: monitor)
            let hookRecorder = AccessibilityHookRecorder()

            let vm = MusicBlockerViewModel(
                musicBlockerService: service,
                accessibilityGrantedHook: hookRecorder.hook()
            )

            vm.isEnabled = true
            let startedOnce = await TestHelpers.eventually(timeout: 1.0) {
                await MainActor.run { monitor.startCallCount >= 1 }
            }
            #expect(startedOnce, "Need isEnabled=true for the AX hook test")

            let startsBefore = monitor.startCallCount
            hookRecorder.fire()
            let startedAgain = await TestHelpers.eventually(timeout: 1.0) {
                await MainActor.run { monitor.startCallCount > startsBefore }
            }
            #expect(startedAgain, "AX granted hook should re-call setEnabled(true) when isEnabled is true")
            cleanupDefaults()
        }

        @Test("Accessibility granted hook does not call setEnabled when isEnabled is false")
        func accessibilityGrantedHookSkipsWhenDisabled() async {
            cleanupDefaults()
            defer { cleanupDefaults() }

            let workspace = FakeWorkspace()
            let monitor = FakePlayKeyMonitor()
            let service = makeService(workspace: workspace, monitor: monitor)
            let hookRecorder = AccessibilityHookRecorder()

            _ = MusicBlockerViewModel(
                musicBlockerService: service,
                accessibilityGrantedHook: hookRecorder.hook()
            )

            let startsBefore = monitor.startCallCount
            hookRecorder.fire()
            await Task.yield()
            await Task.yield()

            #expect(monitor.startCallCount == startsBefore,
                    "AX hook must not call setEnabled when isEnabled is false")
            cleanupDefaults()
        }

        // MARK: - Initial status is "Đã tắt"

        @Test("Initial status is Disabled")
        func initialStatus() {
            cleanupDefaults()
            defer { cleanupDefaults() }

            let workspace = FakeWorkspace()
            let monitor = FakePlayKeyMonitor()
            let service = makeService(workspace: workspace, monitor: monitor)
            let hookRecorder = AccessibilityHookRecorder()

            let vm = MusicBlockerViewModel(
                musicBlockerService: service,
                accessibilityGrantedHook: hookRecorder.hook()
            )

            #expect(vm.status == "Đã tắt")
            #expect(!vm.hasError)
            cleanupDefaults()
        }

        // MARK: - Blocked event message updates status

        @Test("Blocked event updates status to blocked message")
        func blockedEventUpdatesStatus() async {
            cleanupDefaults()
            defer { cleanupDefaults() }

            let workspace = FakeWorkspace()
            let monitor = FakePlayKeyMonitor()
            let service = makeService(workspace: workspace, monitor: monitor)
            let hookRecorder = AccessibilityHookRecorder()

            let vm = MusicBlockerViewModel(
                musicBlockerService: service,
                accessibilityGrantedHook: hookRecorder.hook()
            )

            service.onEvent?(.blocked("Music"))

            let updated = await TestHelpers.eventually(timeout: 1.0) {
                await MainActor.run { vm.status == "Đã chặn Music" }
            }
            #expect(updated, "status should update to 'Blocked Music'")
            #expect(!vm.hasError)
            cleanupDefaults()
        }
    }
}
