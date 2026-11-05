import Foundation
@testable import TranslatZ
import XCTest

final class ScreenCaptureServiceDecisionFlowTests: XCTestCase {
    @MainActor
    func testCaptureWhenPromptShownDoesNotOpenCustomDenialWindow() async {
        var didOpenModal = false
        var didRunCapture = false

        let service = ScreenCaptureService(
            contentRunner: { _, _ in
                didRunCapture = true
                return nil
            },
            permissionChecker: { .promptShownWaitForUser },
            onPermissionDenied: {
                didOpenModal = true
            }
        )

        let result = await service.captureScreenRegionImage()
        XCTAssertNil(result)
        XCTAssertFalse(didOpenModal, "Modal should NOT open when prompt is shown for the first time")
        XCTAssertFalse(didRunCapture)
    }

    @MainActor
    func testCaptureWhenDeniedOpensCustomDenialWindow() async {
        var didOpenModal = false
        var didRunCapture = false

        let service = ScreenCaptureService(
            contentRunner: { _, _ in
                didRunCapture = true
                return nil
            },
            permissionChecker: { .denied },
            onPermissionDenied: {
                didOpenModal = true
            }
        )

        let result = await service.captureScreenRegionImage()
        XCTAssertNil(result)
        XCTAssertTrue(didOpenModal, "Modal should open when permission is denied")
        XCTAssertFalse(didRunCapture)
    }

    func testCheckAccessFlowWithUserDefaults() throws {
        let suiteName = "TranslatZTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }

        // First call: preflight false, request false -> .promptShownWaitForUser
        var decision = ScreenCapturePermission.checkAccess(
            userDefaults: defaults,
            preflight: { false },
            request: { false }
        )
        XCTAssertEqual(decision, .promptShownWaitForUser)

        // Second call: preflight false, request false -> .denied (since already requested)
        decision = ScreenCapturePermission.checkAccess(
            userDefaults: defaults,
            preflight: { false },
            request: { false }
        )
        XCTAssertEqual(decision, .denied)

        // Third call: preflight true -> .proceed
        decision = ScreenCapturePermission.checkAccess(
            userDefaults: defaults,
            preflight: { true },
            request: { false }
        )
        XCTAssertEqual(decision, .proceed)
    }
}
