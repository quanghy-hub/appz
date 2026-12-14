@testable import AppzFoundation
import Foundation
import os
import ServiceManagement
import Testing

/// Fake `SMAppService` để test ánh xạ trạng thái mà không chạm vào login item thật.
private final class FakeLoginItemService: LaunchAtLoginService, @unchecked Sendable {
    var status: SMAppService.Status
    private(set) var registerCallCount = 0
    private(set) var unregisterCallCount = 0
    var registerError: Error?
    var unregisterError: Error?

    init(status: SMAppService.Status) {
        self.status = status
    }

    func register() throws {
        registerCallCount += 1
        if let registerError {
            throw registerError
        }
        status = .enabled
    }

    func unregister() throws {
        unregisterCallCount += 1
        if let unregisterError {
            throw unregisterError
        }
        status = .notRegistered
    }
}

@Suite("AppzFoundation Tests")
struct AppzFoundationTests {
    @Test
    func appLogger() {
        let logger = AppLogger.make(category: "test", subsystem: "com.test.app")
        logger.info("Test log")
        #expect(type(of: logger) == Logger.self)
    }

    @Test
    func launchAtLoginErrorDescription() {
        let err = LaunchAtLoginError.registrationFailed("Domain error")
        #expect(err.localizedDescription.contains("Domain error"))
    }

    // MARK: - LaunchAtLoginManager (inject fake service)

    @MainActor
    @Test
    func launchAtLoginEnabledMapsFromStatus() {
        let service = FakeLoginItemService(status: .enabled)
        let manager = LaunchAtLoginManager(service: service)
        #expect(manager.isEnabled)
        #expect(manager.status == .enabled)
    }

    @MainActor
    @Test
    func launchAtLoginDisabledForEveryNonEnabledStatus() {
        for status: SMAppService.Status in [.notRegistered, .notFound, .requiresApproval] {
            let manager = LaunchAtLoginManager(service: FakeLoginItemService(status: status))
            #expect(!manager.isEnabled, "\(status.rawValue) must not count as enabled")
            #expect(manager.status == status)
        }
    }

    @MainActor
    @Test
    func launchAtLoginEnablingRegistersOnceAndUpdatesPublishedState() throws {
        let service = FakeLoginItemService(status: .notRegistered)
        let manager = LaunchAtLoginManager(service: service)

        try manager.setEnabled(true)

        #expect(service.registerCallCount == 1)
        #expect(service.unregisterCallCount == 0)
        #expect(manager.isEnabled)
        #expect(manager.status == .enabled)

        // Đã enabled thì không register lại
        try manager.setEnabled(true)
        #expect(service.registerCallCount == 1)
    }

    @MainActor
    @Test
    func launchAtLoginEnablingFromRequiresApprovalIsNoOp() throws {
        let service = FakeLoginItemService(status: .requiresApproval)
        let manager = LaunchAtLoginManager(service: service)

        // Đang chờ duyệt trong System Settings: không đăng ký lại, không ném lỗi;
        // trạng thái pending vẫn lộ qua `status` và `isEnabled == false`.
        try manager.setEnabled(true)

        #expect(service.registerCallCount == 0)
        #expect(!manager.isEnabled)
        #expect(manager.status == .requiresApproval)
    }

    @MainActor
    @Test
    func launchAtLoginDisablingUnregistersAndClearsState() throws {
        let service = FakeLoginItemService(status: .enabled)
        let manager = LaunchAtLoginManager(service: service)

        try manager.setEnabled(false)

        #expect(service.unregisterCallCount == 1)
        #expect(!manager.isEnabled)
        #expect(manager.status == .notRegistered)

        try manager.setEnabled(false)
        #expect(service.unregisterCallCount == 1)
    }

    @MainActor
    @Test
    func launchAtLoginPropagatesRegistrationErrors() {
        let service = FakeLoginItemService(status: .notRegistered)
        service.registerError = NSError(domain: "SMAppServiceErrorDomain", code: 1)
        let manager = LaunchAtLoginManager(service: service)

        do {
            try manager.setEnabled(true)
            Issue.record("setEnabled(true) should throw when register fails")
        } catch let error as LaunchAtLoginError {
            #expect(error.errorDescription?.contains("Failed to enable launch at login") == true)
        } catch {
            Issue.record("unexpected error: \(error)")
        }
        #expect(!manager.isEnabled)
        #expect(manager.status == .notRegistered)
    }

    @MainActor
    @Test
    func launchAtLoginPropagatesUnregistrationErrors() {
        let service = FakeLoginItemService(status: .enabled)
        service.unregisterError = NSError(domain: "SMAppServiceErrorDomain", code: 2)
        let manager = LaunchAtLoginManager(service: service)

        do {
            try manager.setEnabled(false)
            Issue.record("setEnabled(false) should throw when unregister fails")
        } catch let error as LaunchAtLoginError {
            #expect(error.errorDescription?.contains("Failed to disable launch at login") == true)
        } catch {
            Issue.record("unexpected error: \(error)")
        }
        #expect(manager.isEnabled)
    }

    @MainActor
    @Test
    func launchAtLoginRefreshReadsStatusFromService() {
        let service = FakeLoginItemService(status: .notRegistered)
        let manager = LaunchAtLoginManager(service: service)
        service.status = .enabled
        manager.refresh()
        #expect(manager.isEnabled)
        service.status = .requiresApproval
        manager.refresh()
        #expect(!manager.isEnabled)
    }

    @Test
    func instanceGuardNeverStopsTestHost() async {
        #expect(AppInstanceGuard.isRunningTests)
        #expect(await AppInstanceGuard.shouldContinueLaunching(policy: .keepExisting))
        #expect(await AppInstanceGuard.shouldContinueLaunching(policy: .replaceExisting))
    }

    @Test
    func instanceGuardWaitStopsOnConditionOrTimeout() {
        var calls = 0
        let start = Date()
        #expect(AppInstanceGuard.wait(timeout: 2) {
            calls += 1
            return calls >= 3
        })
        #expect(Date().timeIntervalSince(start) < 1)

        let timeoutStart = Date()
        #expect(!AppInstanceGuard.wait(timeout: 0.2) { false })
        #expect(Date().timeIntervalSince(timeoutStart) >= 0.2)
    }

    @Test
    func systemSettingsURLs() {
        #expect(SystemSettingsURLs.accessibility.absoluteString.contains("Privacy_Accessibility"))
        #expect(SystemSettingsURLs.screenCapture.absoluteString.contains("Privacy_ScreenCapture"))
        #expect(SystemSettingsURLs.inputMonitoring.absoluteString.contains("Privacy_ListenEvent"))
        #expect(SystemSettingsURLs.automation.absoluteString.contains("Privacy_Automation"))
        #expect(SystemSettingsURLs.keyboard.absoluteString.contains("Keyboard-Settings"))
    }
}
