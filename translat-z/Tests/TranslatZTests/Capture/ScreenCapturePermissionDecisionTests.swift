import Foundation
@testable import TranslatZ
import XCTest

final class ScreenCapturePermissionDecisionTests: XCTestCase {
    struct Scenario {
        let preflight: Bool
        let alreadyRequested: Bool
        let reqResult: Bool
        let expected: ScreenCapturePermission.Decision
    }

    func testDecisionTableAllCombinations() {
        // (preflightGranted, alreadyRequestedBefore, requestResult) -> expected Decision
        let cases: [Scenario] = [
            // Preflight granted -> proceed (requestResult doesn't matter, not requested)
            Scenario(preflight: true, alreadyRequested: false, reqResult: false, expected: .proceed),
            Scenario(preflight: true, alreadyRequested: false, reqResult: true, expected: .proceed),
            Scenario(preflight: true, alreadyRequested: true, reqResult: false, expected: .proceed),
            Scenario(preflight: true, alreadyRequested: true, reqResult: true, expected: .proceed),

            // Preflight false, not requested before, requestResult false (macOS shows system prompt)
            Scenario(preflight: false, alreadyRequested: false, reqResult: false, expected: .promptShownWaitForUser),
            // Preflight false, not requested before, requestResult true (instantly granted)
            Scenario(preflight: false, alreadyRequested: false, reqResult: true, expected: .proceed),

            // Preflight false, alreadyRequested before, requestResult false -> denied (user previously denied/did not grant)
            Scenario(preflight: false, alreadyRequested: true, reqResult: false, expected: .denied),
            // Preflight false, alreadyRequested before, requestResult true -> proceed
            Scenario(preflight: false, alreadyRequested: true, reqResult: true, expected: .proceed)
        ]

        for scenario in cases {
            let decision = ScreenCapturePermission.decide(
                preflightGranted: scenario.preflight,
                alreadyRequestedBefore: scenario.alreadyRequested,
                requestResult: scenario.reqResult
            )
            XCTAssertEqual(
                decision,
                scenario.expected,
                "Failed for preflight=\(scenario.preflight), alreadyRequested=\(scenario.alreadyRequested), reqResult=\(scenario.reqResult)"
            )
        }
    }
}
