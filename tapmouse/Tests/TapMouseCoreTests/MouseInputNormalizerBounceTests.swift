@testable import TapMouseCore
import XCTest

/// Kiểm tra isBounceResume dùng khoảng cách Euclidean thay vì hình vuông (item 5).
/// Trước khi fix, dùng `xDelta <= max && yDelta <= max` → (3,3) qua ngưỡng bounce
/// nhưng hypot(3,3) ≈ 4.24 > 4.0 → không phải bounce → deliverThenDeliver.
/// Sau khi fix dùng hypot: (3,3) ≈ 4.24 > 4.0 → không suppress → deliverThenDeliver.
/// (4,0) = 4.0 ≤ 4.0 → bounce → suppress.
/// (4,4) ≈ 5.66 > 4.0 → không suppress → deliverThenDeliver.
final class MouseInputNormalizerBounceTests: XCTestCase {
    private let button = MouseButton.right
    private let baseLocation = MouseInputLocation(x: 200, y: 300)

    // MARK: - Euclidean boundary tests (item 5)

    /// (3,3): hypot = 4.24 > 4.0 → không phải bounce → deliverThenDeliver
    func testDiagonal3x3IsNotBounce() {
        var normalizer = makeNormalizer()
        let down = sample(.down, at: 0, location: baseLocation)
        let up = sample(.up, at: 0.03, location: baseLocation)
        let nextDown = sample(
            .down,
            at: 0.045,
            location: MouseInputLocation(x: baseLocation.x + 3, y: baseLocation.y + 3)
        )

        _ = normalizer.handle(down)
        _ = normalizer.handle(up)
        // hypot(3,3) ≈ 4.24 > 4.0 → NOT bounce
        XCTAssertEqual(
            normalizer.handle(nextDown),
            .deliverThenDeliver(up, nextDown),
            "hypot(3,3) ≈ 4.24 > 4.0 nên không phải bounce"
        )
    }

    /// (4,0): hypot = 4.0 ≤ 4.0 → bounce → suppress
    func testExactBounceDistance4x0IsSuppress() {
        var normalizer = makeNormalizer()
        let down = sample(.down, at: 0, location: baseLocation)
        let up = sample(.up, at: 0.03, location: baseLocation)
        let nextDown = sample(
            .down,
            at: 0.045,
            location: MouseInputLocation(x: baseLocation.x + 4, y: baseLocation.y)
        )

        _ = normalizer.handle(down)
        _ = normalizer.handle(up)
        // hypot(4,0) = 4.0 ≤ 4.0 → bounce
        XCTAssertEqual(
            normalizer.handle(nextDown),
            .suppress,
            "hypot(4,0) = 4.0 ≤ 4.0 nên phải suppress"
        )
    }

    /// (4,4): hypot = 5.66 > 4.0 → không phải bounce → deliverThenDeliver
    func testDiagonal4x4IsNotBounce() {
        var normalizer = makeNormalizer()
        let down = sample(.down, at: 0, location: baseLocation)
        let up = sample(.up, at: 0.03, location: baseLocation)
        let nextDown = sample(
            .down,
            at: 0.045,
            location: MouseInputLocation(x: baseLocation.x + 4, y: baseLocation.y + 4)
        )

        _ = normalizer.handle(down)
        _ = normalizer.handle(up)
        // hypot(4,4) ≈ 5.66 > 4.0 → NOT bounce
        XCTAssertEqual(
            normalizer.handle(nextDown),
            .deliverThenDeliver(up, nextDown),
            "hypot(4,4) ≈ 5.66 > 4.0 nên không phải bounce"
        )
    }

    /// Khoảng cách 0 (cùng vị trí) → bounce → suppress
    func testZeroDistanceBounceIsSuppress() {
        var normalizer = makeNormalizer()
        let down = sample(.down, at: 0, location: baseLocation)
        let up = sample(.up, at: 0.03, location: baseLocation)
        let nextDown = sample(.down, at: 0.045, location: baseLocation)

        _ = normalizer.handle(down)
        _ = normalizer.handle(up)
        XCTAssertEqual(normalizer.handle(nextDown), .suppress)
    }

    /// Khoảng cách vừa vượt ngưỡng (4.001) → không phải bounce → deliverThenDeliver
    func testJustOverBounceDistanceIsNotBounce() {
        var normalizer = makeNormalizer()
        let down = sample(.down, at: 0, location: baseLocation)
        let up = sample(.up, at: 0.03, location: baseLocation)
        // hypot(4.001, 0) = 4.001 > 4.0
        let nextDown = sample(
            .down,
            at: 0.045,
            location: MouseInputLocation(x: baseLocation.x + 4.001, y: baseLocation.y)
        )

        _ = normalizer.handle(down)
        _ = normalizer.handle(up)
        XCTAssertEqual(
            normalizer.handle(nextDown),
            .deliverThenDeliver(up, nextDown),
            "hypot(4.001,0) > 4.0 nên không phải bounce"
        )
    }

    // MARK: - Existing behavior must stay green

    /// Bounce cùng vị trí trong grace period → suppress
    func testBounceAtSameLocationIsStillSuppressed() {
        var normalizer = makeNormalizer()
        let down = sample(.down, at: 0, location: baseLocation)
        let falseUp = sample(.up, at: 0.0375, location: baseLocation)
        let resumedDown = sample(.down, at: 0.0528, location: baseLocation)

        _ = normalizer.handle(down)
        _ = normalizer.handle(falseUp)
        XCTAssertEqual(normalizer.handle(resumedDown), .suppress)
    }

    // MARK: - Helpers

    private func makeNormalizer() -> MouseInputNormalizer {
        MouseInputNormalizer(configuration: .init(
            releaseGracePeriod: TapMouseConstants.bounceGracePeriod,
            maximumBouncePressDuration: 0.06,
            maximumBounceDistance: TapMouseConstants.maximumBounceDistance
        ))
    }

    private func sample(
        _ phase: MouseInputPhase,
        at timestamp: TimeInterval,
        location: MouseInputLocation
    ) -> MouseInputSample {
        MouseInputSample(button: button, phase: phase, timestamp: timestamp, location: location)
    }
}
