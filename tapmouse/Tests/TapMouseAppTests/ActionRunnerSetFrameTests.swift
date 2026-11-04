import ApplicationServices
import TapMouseCore
import XCTest

@MainActor
final class ActionRunnerSetFrameTests: XCTestCase {
    func testSetFrameAppliesPositionThenSizeThenPositionAgain() {
        let runner = ActionRunner(scheduler: ManualScheduler())
        var appliedAttributes: [String] = []

        let dummyElement = AXUIElementCreateSystemWide()
        let frame = NSRect(x: 100, y: 200, width: 400, height: 300)

        runner.setFrame(frame, for: dummyElement) { _, attribute, _ in
            appliedAttributes.append(attribute as String)
            return .success
        }

        XCTAssertEqual(
            appliedAttributes,
            [
                kAXPositionAttribute as String,
                kAXSizeAttribute as String,
                kAXPositionAttribute as String
            ],
            "setFrame must set position, size, and position again to avoid window clamping"
        )
    }
}
