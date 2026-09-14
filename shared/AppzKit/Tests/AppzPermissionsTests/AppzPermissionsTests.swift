import Testing
import Foundation
import AppKit
@testable import AppzPermissions
import AppzFoundation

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
    func testCoordinatorInitialStateAndGrantedLogic() {
        let mock = MockPermissionChecker()
        mock.states[.accessibility] = true
        mock.states[.screenCapture] = false

        let items = [
            PermissionItem(type: .accessibility, title: "Accessibility", description: "Test", iconSystemName: "hand.raised", isRequired: true),
            PermissionItem(type: .screenCapture, title: "Screen Recording", description: "Test", iconSystemName: "rectangle.dashed.badge.record", isRequired: true)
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
    func testRequestPermissionDelegatesToChecker() {
        let mock = MockPermissionChecker()
        let items = [
            PermissionItem(type: .accessibility, title: "Accessibility", description: "Test", iconSystemName: "hand.raised")
        ]

        let coordinator = PermissionCoordinator(
            appIdentity: AppIdentity(name: "TestApp", iconSystemName: "app"),
            items: items,
            checker: mock
        )

        coordinator.requestPermission(for: items[0])
        #expect(mock.requestedTypes.contains(.accessibility))
    }
}
