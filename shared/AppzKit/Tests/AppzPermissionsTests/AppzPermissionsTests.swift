import AppKit
import AppzFoundation
@testable import AppzPermissions
import Combine
import Foundation
import Testing

final class MockPermissionChecker: PermissionChecking, @unchecked Sendable {
    var states: [MacPermissionType: Bool] = [:]
    var requestedTypes: [MacPermissionType] = []

    func isGranted(for type: MacPermissionType) -> Bool {
        states[type] ?? false
    }

    func request(for type: MacPermissionType) {
        requestedTypes.append(type)
    }
}

@Suite("AppzPermissions Tests")
struct AppzPermissionsTests {
    @Test @MainActor
    func coordinatorInitialStateAndGrantedLogic() {
        let mock = MockPermissionChecker()
        mock.states[.accessibility] = true
        mock.states[.screenCapture] = false

        let items = [
            PermissionItem(type: .accessibility, title: "Accessibility", description: "Test", iconSystemName: "hand.raised", isRequired: true),
            PermissionItem(
                type: .screenCapture,
                title: "Screen Recording",
                description: "Test",
                iconSystemName: "rectangle.dashed.badge.record",
                isRequired: true
            )
        ]

        let coordinator = PermissionCoordinator(
            appIdentity: AppIdentity(name: "TestApp", iconSystemName: "app"),
            items: items,
            checker: mock
        )

        #expect(coordinator.isGranted(for: items[0]) == true)
        #expect(coordinator.isGranted(for: items[1]) == false)
        #expect(coordinator.allRequiredGranted == false)
        #expect(coordinator.anyMissing == true)

        // Grant second permission
        mock.states[.screenCapture] = true
        coordinator.checkPermissions(notifyIfChanged: true)

        #expect(coordinator.isGranted(for: items[1]) == true)
        #expect(coordinator.allRequiredGranted == true)
        #expect(coordinator.anyMissing == false)
    }

    @Test @MainActor
    func fasterMonitoringRequestRestartsSlowerLoop() {
        let coordinator = makeMissingAccessibilityCoordinator().coordinator
        coordinator.stopMonitoring()

        coordinator.startMonitoring(interval: 2.0)
        coordinator.startMonitoring(interval: 0.8)
        #expect(coordinator.monitoringInterval == 0.8)

        coordinator.startMonitoring(interval: 5.0)
        #expect(coordinator.monitoringInterval == 0.8)

        coordinator.stopMonitoring()
        #expect(coordinator.monitoringInterval == nil)
        #expect(!coordinator.isMonitoring)
    }

    @Test @MainActor
    func unchangedCheckDoesNotPublish() {
        let (coordinator, mock) = makeMissingAccessibilityCoordinator()
        coordinator.stopMonitoring()
        var changes = 0
        let subscription = coordinator.objectWillChange.sink { changes += 1 }

        coordinator.checkPermissions(notifyIfChanged: false)
        coordinator.checkPermissions(notifyIfChanged: false)
        #expect(changes == 0)

        mock.states[.accessibility] = true
        coordinator.checkPermissions(notifyIfChanged: false)
        #expect(changes == 1)
        subscription.cancel()
    }

    @MainActor
    private func makeMissingAccessibilityCoordinator() -> (coordinator: PermissionCoordinator, mock: MockPermissionChecker) {
        let mock = MockPermissionChecker()
        mock.states[.accessibility] = false
        let coordinator = PermissionCoordinator(
            appIdentity: AppIdentity(name: "TestApp", iconSystemName: "app"),
            items: [PermissionItem(type: .accessibility, title: "AX", description: "Test", iconSystemName: "hand.raised")],
            checker: mock
        )
        return (coordinator, mock)
    }

    @Test @MainActor
    func closingPermissionWindowKeepsMonitoringOnlyWhileMissing() {
        let mock = MockPermissionChecker()
        mock.states[.accessibility] = false
        let coordinator = PermissionCoordinator(
            appIdentity: AppIdentity(name: "TestApp", iconSystemName: "app"),
            items: [PermissionItem(type: .accessibility, title: "AX", description: "Test", iconSystemName: "hand.raised")],
            checker: mock
        )
        let controller = AppzPermissionWindowController(coordinator: coordinator)
        let closing = Notification(name: NSWindow.willCloseNotification)

        controller.windowWillClose(closing)
        #expect(coordinator.isMonitoring)

        mock.states[.accessibility] = true
        coordinator.checkPermissions(notifyIfChanged: false)
        controller.windowWillClose(closing)
        #expect(!coordinator.isMonitoring)
    }

    @Test @MainActor
    func requestPermissionDelegatesToCheckerAndOpensSettingsWhenMissing() {
        let mock = MockPermissionChecker()
        mock.states[.accessibility] = false
        let items = [
            PermissionItem(type: .accessibility, title: "Accessibility", description: "Test", iconSystemName: "hand.raised")
        ]

        var openedURLs: [URL] = []
        let coordinator = PermissionCoordinator(
            appIdentity: AppIdentity(name: "TestApp", iconSystemName: "app"),
            items: items,
            checker: mock,
            openSystemSettings: { openedURLs.append($0) }
        )
        coordinator.stopMonitoring()

        coordinator.requestPermission(for: items[0])
        #expect(mock.requestedTypes.contains(.accessibility))
        // Còn thiếu quyền: mở System Settings để người dùng bật tay.
        #expect(openedURLs == [SystemSettingsURLs.accessibility])
        coordinator.stopMonitoring()
    }

    /// Regression: trước đây `requestPermission` luôn mở System Settings (kể cả khi đã có quyền),
    /// và `swift test` thực sự mở app System Settings.
    @Test @MainActor
    func requestPermissionDoesNotOpenSettingsWhenAlreadyGranted() {
        let mock = MockPermissionChecker()
        mock.states[.accessibility] = true
        let items = [
            PermissionItem(type: .accessibility, title: "Accessibility", description: "Test", iconSystemName: "hand.raised")
        ]

        var openedURLs: [URL] = []
        let coordinator = PermissionCoordinator(
            appIdentity: AppIdentity(name: "TestApp", iconSystemName: "app"),
            items: items,
            checker: mock,
            openSystemSettings: { openedURLs.append($0) }
        )
        coordinator.stopMonitoring()

        coordinator.requestPermission(for: items[0])
        #expect(openedURLs.isEmpty)
        coordinator.stopMonitoring()
    }

    /// Mặc định (không inject) không được mở System Settings trong tiến trình test.
    @Test @MainActor
    func openSettingsIsNoOpUnderTests() {
        #expect(AppInstanceGuard.isRunningTests)
        let coordinator = PermissionCoordinator(
            appIdentity: AppIdentity(name: "TestApp", iconSystemName: "app"),
            items: [PermissionItem(type: .accessibility, title: "AX", description: "Test", iconSystemName: "hand.raised")],
            checker: MockPermissionChecker()
        )
        // Chỉ cần không mở app thật; hàm phải trả về ngay.
        coordinator.openSettings(for: PermissionItem(type: .accessibility, title: "AX", description: "T", iconSystemName: "a"))
    }

    @Test @MainActor
    func monitoringSleepClampsInvalidIntervals() {
        // Khoảng âm từng làm `UInt64(interval * 1e9)` trap.
        #expect(PermissionCoordinator.monitoringSleepNanoseconds(for: -1) == 0)
        #expect(PermissionCoordinator.monitoringSleepNanoseconds(for: -0.5) == 0)
        #expect(PermissionCoordinator.monitoringSleepNanoseconds(for: 0) == 0)
        #expect(PermissionCoordinator.monitoringSleepNanoseconds(for: .nan) == 0)
        #expect(PermissionCoordinator.monitoringSleepNanoseconds(for: .infinity) == 0)
        #expect(PermissionCoordinator.monitoringSleepNanoseconds(for: 0.8) == 800_000_000)
        #expect(PermissionCoordinator.monitoringSleepNanoseconds(for: 3600) == 3_600_000_000_000)
        // Không tràn UInt64 với khoảng cực lớn.
        #expect(PermissionCoordinator.monitoringSleepNanoseconds(for: 1e30) == 3_600_000_000_000)
    }

    // MARK: - MacPermissionType defaultSettingsURL

    @Test
    func macPermissionTypeSettingsURLs() {
        #expect(MacPermissionType.accessibility.defaultSettingsURL.absoluteString.contains("Privacy_Accessibility"))
        #expect(MacPermissionType.screenCapture.defaultSettingsURL.absoluteString.contains("Privacy_ScreenCapture"))
        #expect(MacPermissionType.inputMonitoring.defaultSettingsURL.absoluteString.contains("Privacy_ListenEvent"))
        #expect(MacPermissionType.automation().defaultSettingsURL.absoluteString.contains("Privacy_Automation"))
        #expect(MacPermissionType.accessibility.defaultSettingsURL == SystemSettingsURLs.accessibility)
        #expect(MacPermissionType.inputMonitoring.defaultSettingsURL == SystemSettingsURLs.inputMonitoring)
    }

    @Test
    func isGrantedMatchesSystemChecker() {
        #expect(MacPermissionType.accessibility.isGranted == SystemPermissionChecker().isGranted(for: .accessibility))
    }

    @Test
    func macPermissionTypeHashEquality() {
        #expect(MacPermissionType.accessibility == MacPermissionType.accessibility)
        #expect(MacPermissionType.screenCapture == MacPermissionType.screenCapture)
        #expect(MacPermissionType.inputMonitoring == MacPermissionType.inputMonitoring)
        #expect(MacPermissionType.automation() == MacPermissionType.automation())
        #expect(MacPermissionType.automation(bundleIdentifier: "com.apple.finder") == MacPermissionType.automation(bundleIdentifier: "com.apple.finder"))
    }

    @Test
    func macPermissionTypeHashInequality() {
        #expect(MacPermissionType.accessibility != MacPermissionType.screenCapture)
        #expect(MacPermissionType.inputMonitoring != MacPermissionType.accessibility)
        #expect(MacPermissionType.automation(bundleIdentifier: "com.a") != MacPermissionType.automation(bundleIdentifier: "com.b"))
    }

    @Test
    func macPermissionTypeUsableAsHashKey() {
        var dict: [MacPermissionType: String] = [:]
        dict[.accessibility] = "a"
        dict[.screenCapture] = "b"
        dict[.inputMonitoring] = "c"
        dict[.automation()] = "d"
        #expect(dict[.accessibility] == "a")
        #expect(dict[.screenCapture] == "b")
        #expect(dict[.inputMonitoring] == "c")
        #expect(dict[.automation()] == "d")
    }

    // MARK: - PermissionItem

    @Test
    func permissionItemDefaultID() {
        let item = PermissionItem(type: .accessibility, title: "A", description: "B", iconSystemName: "icon")
        #expect(!item.id.isEmpty)
        // Default id is String(describing: type)
        #expect(item.id == String(describing: MacPermissionType.accessibility))
    }

    @Test
    func permissionItemCustomID() {
        let item = PermissionItem(id: "my-custom-id", type: .screenCapture, title: "Screen", description: "Desc", iconSystemName: "icon")
        #expect(item.id == "my-custom-id")
    }

    @Test
    func permissionItemDefaultIsRequired() {
        // isRequired defaults to true
        let item = PermissionItem(type: .accessibility, title: "A", description: "B", iconSystemName: "icon")
        #expect(item.isRequired == true)
    }

    @Test
    func permissionItemOptional() {
        let item = PermissionItem(type: .screenCapture, title: "Screen", description: "Optional", iconSystemName: "icon", isRequired: false)
        #expect(item.isRequired == false)
    }

    @Test
    func permissionItemProperties() {
        let item = PermissionItem(type: .inputMonitoring, title: "Input", description: "Monitor keys", iconSystemName: "keyboard")
        #expect(item.type == .inputMonitoring)
        #expect(item.title == "Input")
        #expect(item.description == "Monitor keys")
        #expect(item.iconSystemName == "keyboard")
    }
}

extension AppzPermissionsTests {
    // MARK: - PermissionCoordinator - allRequiredGranted with optional items

    @Test @MainActor
    func coordinatorOptionalItemDoesNotBlockAllRequired() {
        let mock = MockPermissionChecker()
        mock.states[.accessibility] = true
        mock.states[.screenCapture] = false

        let items = [
            PermissionItem(type: .accessibility, title: "A", description: "", iconSystemName: "a", isRequired: true),
            PermissionItem(type: .screenCapture, title: "S", description: "", iconSystemName: "s", isRequired: false)
        ]

        let coordinator = PermissionCoordinator(
            appIdentity: AppIdentity(name: "TestApp", iconSystemName: "app"),
            items: items,
            checker: mock
        )

        // Required permission granted; optional not granted — should still be "all required granted"
        #expect(coordinator.allRequiredGranted == true)
        #expect(coordinator.anyMissing == false)
    }

    @Test @MainActor
    func coordinatorAllRequiredGrantedWithNoItems() {
        let mock = MockPermissionChecker()
        let coordinator = PermissionCoordinator(
            appIdentity: AppIdentity(name: "TestApp", iconSystemName: "app"),
            items: [],
            checker: mock
        )
        // No items -> vacuously all granted
        #expect(coordinator.allRequiredGranted == true)
        #expect(coordinator.anyMissing == false)
    }

    @Test @MainActor
    func coordinatorGrantedStatesArePopulated() {
        let mock = MockPermissionChecker()
        mock.states[.accessibility] = true
        mock.states[.screenCapture] = false

        let items = [
            PermissionItem(type: .accessibility, title: "A", description: "", iconSystemName: "a"),
            PermissionItem(type: .screenCapture, title: "S", description: "", iconSystemName: "s")
        ]

        let coordinator = PermissionCoordinator(
            appIdentity: AppIdentity(name: "TestApp", iconSystemName: "app"),
            items: items,
            checker: mock
        )

        #expect(coordinator.grantedStates.count == 2)
        #expect(coordinator.grantedStates[items[0].id] == true)
        #expect(coordinator.grantedStates[items[1].id] == false)
    }

    @Test @MainActor
    func coordinatorCheckPermissionsUpdatesGrantedStates() {
        let mock = MockPermissionChecker()
        mock.states[.accessibility] = false

        let items = [
            PermissionItem(type: .accessibility, title: "A", description: "", iconSystemName: "a")
        ]

        let coordinator = PermissionCoordinator(
            appIdentity: AppIdentity(name: "TestApp", iconSystemName: "app"),
            items: items,
            checker: mock
        )

        #expect(coordinator.grantedStates[items[0].id] == false)

        mock.states[.accessibility] = true
        coordinator.checkPermissions(notifyIfChanged: false)

        #expect(coordinator.grantedStates[items[0].id] == true)
    }

    @Test @MainActor
    func coordinatorOnPermissionsChangedCallback() {
        let mock = MockPermissionChecker()
        mock.states[.accessibility] = false

        let items = [
            PermissionItem(type: .accessibility, title: "A", description: "", iconSystemName: "a")
        ]

        let coordinator = PermissionCoordinator(
            appIdentity: AppIdentity(name: "TestApp", iconSystemName: "app"),
            items: items,
            checker: mock
        )

        var callbackFired = false
        coordinator.onPermissionsChanged = { callbackFired = true }

        // First check after init sets grantedStates so prev != nil; change from false -> true triggers callback
        mock.states[.accessibility] = true
        coordinator.checkPermissions(notifyIfChanged: true)

        #expect(callbackFired == true)
    }

    @Test @MainActor
    func coordinatorOnAllRequiredGrantedCallback() {
        let mock = MockPermissionChecker()
        mock.states[.accessibility] = false

        let items = [
            PermissionItem(type: .accessibility, title: "A", description: "", iconSystemName: "a", isRequired: true)
        ]

        let coordinator = PermissionCoordinator(
            appIdentity: AppIdentity(name: "TestApp", iconSystemName: "app"),
            items: items,
            checker: mock
        )

        var allGrantedFired = false
        coordinator.onAllRequiredGranted = { allGrantedFired = true }

        mock.states[.accessibility] = true
        coordinator.checkPermissions(notifyIfChanged: true)

        #expect(allGrantedFired == true)
    }

    @Test @MainActor
    func coordinatorOnAllRequiredGrantedNotFiredWhenStillMissing() {
        let mock = MockPermissionChecker()
        mock.states[.accessibility] = false
        mock.states[.screenCapture] = false

        let items = [
            PermissionItem(type: .accessibility, title: "A", description: "", iconSystemName: "a", isRequired: true),
            PermissionItem(type: .screenCapture, title: "S", description: "", iconSystemName: "s", isRequired: true)
        ]

        let coordinator = PermissionCoordinator(
            appIdentity: AppIdentity(name: "TestApp", iconSystemName: "app"),
            items: items,
            checker: mock
        )

        var allGrantedFired = false
        coordinator.onAllRequiredGranted = { allGrantedFired = true }

        // Only grant accessibility, still missing screenCapture
        mock.states[.accessibility] = true
        coordinator.checkPermissions(notifyIfChanged: true)

        #expect(allGrantedFired == false)
    }

    @Test @MainActor
    func coordinatorIsGrantedForTypePassesThroughToChecker() {
        let mock = MockPermissionChecker()
        mock.states[.accessibility] = true
        mock.states[.screenCapture] = false

        let coordinator = PermissionCoordinator(
            appIdentity: AppIdentity(name: "TestApp", iconSystemName: "app"),
            items: [],
            checker: mock
        )

        #expect(coordinator.isGranted(for: .accessibility) == true)
        #expect(coordinator.isGranted(for: .screenCapture) == false)
    }

    @Test @MainActor
    func coordinatorRequestMultipleTypes() {
        let mock = MockPermissionChecker()
        let items = [
            PermissionItem(type: .accessibility, title: "A", description: "", iconSystemName: "a"),
            PermissionItem(type: .screenCapture, title: "S", description: "", iconSystemName: "s")
        ]

        let coordinator = PermissionCoordinator(
            appIdentity: AppIdentity(name: "TestApp", iconSystemName: "app"),
            items: items,
            checker: mock
        )

        coordinator.requestPermission(for: items[0])
        coordinator.requestPermission(for: items[1])

        #expect(mock.requestedTypes.contains(.accessibility))
        #expect(mock.requestedTypes.contains(.screenCapture))
    }

    // MARK: - AppIdentity

    @Test
    func appIdentityDefaultSubtitle() {
        let identity = AppIdentity(name: "TestApp", iconSystemName: "app")
        #expect(identity.name == "TestApp")
        #expect(!identity.subtitle.isEmpty)
        #expect(identity.iconSystemName == "app")
    }

    @Test
    func appIdentityCustomSubtitle() {
        let identity = AppIdentity(name: "TestApp", subtitle: "Custom subtitle", iconSystemName: "app")
        #expect(identity.subtitle == "Custom subtitle")
    }
}
