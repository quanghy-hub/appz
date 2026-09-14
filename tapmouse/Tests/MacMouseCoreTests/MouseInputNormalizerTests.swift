@testable import MacMouseCore
import XCTest

final class MouseInputNormalizerTests: XCTestCase {
    private let button = MouseButton.right
    private let location = MouseInputLocation(x: 200, y: 300)

    func testSingleClickDelaysOnlyRelease() {
        var normalizer = MouseInputNormalizer()
        let down = sample(.down, at: 0)
        let up = sample(.up, at: 0.12)

        XCTAssertEqual(normalizer.handle(down), .deliver(down))
        XCTAssertEqual(normalizer.handle(up), .delayRelease(button, 0.03))
        XCTAssertEqual(normalizer.releasePending(for: button), up)
    }

    func testBounceTracePreservesSingleHeldInput() {
        var normalizer = MouseInputNormalizer()
        let down = sample(.down, at: 0)
        let falseUp = sample(.up, at: 0.0375)
        let resumedDown = sample(.down, at: 0.0528)
        let finalUp = sample(.up, at: 0.2926)

        XCTAssertEqual(normalizer.handle(down), .deliver(down))
        XCTAssertEqual(normalizer.handle(falseUp), .delayRelease(button, 0.03))
        XCTAssertEqual(normalizer.handle(resumedDown), .suppress)
        XCTAssertEqual(normalizer.handle(finalUp), .delayRelease(button, 0.03))
        XCTAssertEqual(normalizer.releasePending(for: button), finalUp)
    }

    func testNormalDoubleClickPreservesBothClicks() {
        var normalizer = MouseInputNormalizer()
        let firstDown = sample(.down, at: 0)
        let firstUp = sample(.up, at: 0.10)
        let secondDown = sample(.down, at: 0.18)

        XCTAssertEqual(normalizer.handle(firstDown), .deliver(firstDown))
        XCTAssertEqual(normalizer.handle(firstUp), .delayRelease(button, 0.03))
        XCTAssertEqual(
            normalizer.handle(secondDown),
            .deliverThenDeliver(firstUp, secondDown)
        )
    }

    func testMovementPreventsBounceMerge() {
        var normalizer = MouseInputNormalizer()
        let down = sample(.down, at: 0)
        let up = sample(.up, at: 0.03)
        let movedDown = MouseInputSample(
            button: button,
            phase: .down,
            timestamp: 0.045,
            location: MouseInputLocation(x: 205, y: 300)
        )

        _ = normalizer.handle(down)
        _ = normalizer.handle(up)
        XCTAssertEqual(normalizer.handle(movedDown), .deliverThenDeliver(up, movedDown))
    }

    func testResetDiscardsPendingRelease() {
        var normalizer = MouseInputNormalizer()
        _ = normalizer.handle(sample(.down, at: 0))
        _ = normalizer.handle(sample(.up, at: 0.1))

        normalizer.reset()

        XCTAssertNil(normalizer.releasePending(for: button))
    }

    private func sample(_ phase: MouseInputPhase, at timestamp: TimeInterval) -> MouseInputSample {
        MouseInputSample(button: button, phase: phase, timestamp: timestamp, location: location)
    }
}
