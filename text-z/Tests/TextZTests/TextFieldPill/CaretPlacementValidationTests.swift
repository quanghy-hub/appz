import CoreGraphics
import Testing

/// Validation of AX caret-rect candidates: pure logic only, no live AX.
@Suite("CaretPlacementValidation")
struct CaretPlacementValidationTests {
    private let screens = [CGRect(x: 0, y: 0, width: 1000, height: 700)]

    @Test("Zero rect is not usable even with a screen at the origin")
    func zeroRectNotUsable() {
        #expect(!CaretPlacement.isUsable(CGRect(x: 0, y: 0, width: 0, height: 0), screenFrames: screens))
    }

    @Test("Rect completely below/outside all screens is not usable")
    func outsideScreensNotUsable() {
        let rect = CGRect(x: 100, y: -1000, width: 10, height: 16)
        #expect(!CaretPlacement.isUsable(rect, screenFrames: screens))
    }

    @Test("Caret-like rect (width 0, height 16) inside a screen is usable")
    func caretLikeRectUsable() {
        let rect = CGRect(x: 400, y: 400, width: 0, height: 16)
        #expect(CaretPlacement.isUsable(rect, screenFrames: screens))
    }

    @Test("firstUsable skips a zero rect and returns the next usable candidate")
    func firstUsableSkipsZero() {
        let good = CGRect(x: 400, y: 400, width: 0, height: 16)
        let chosen = CaretPlacement.firstUsable(
            [CGRect(x: 0, y: 0, width: 0, height: 0), nil, good],
            screenFrames: screens
        )
        #expect(chosen == good)
    }

    @Test("firstUsable returns nil when none usable")
    func firstUsableNone() {
        let chosen = CaretPlacement.firstUsable(
            [CGRect(x: 0, y: 0, width: 0, height: 0), nil, CGRect(x: 100, y: -1000, width: 10, height: 16)],
            screenFrames: screens
        )
        #expect(chosen == nil)
    }

    @Test("scaled() multiplies origin and size")
    func scaledMultiplies() {
        let rect = CGRect(x: 100, y: 200, width: 10, height: 20)
        #expect(CaretPlacement.scaled(rect, by: 0.5) == CGRect(x: 50, y: 100, width: 5, height: 10))
    }

    @Test("firstUsable returns a zero-size point at (0,10) via pass 2")
    func firstUsableReturnsPoint() {
        let point = CGRect(x: 0, y: 10, width: 0, height: 0)
        let chosen = CaretPlacement.firstUsable([point], screenFrames: screens)
        #expect(chosen == point)
    }

    @Test("firstUsable rejects a point at a screen-frame corner (0,700)")
    func firstUsableRejectsFrameCornerPoint() {
        let point = CGRect(x: 0, y: 700, width: 0, height: 0)
        let chosen = CaretPlacement.firstUsable([point], screenFrames: screens)
        #expect(chosen == nil)
    }

    @Test("firstUsable rejects an off-screen point (-500,10)")
    func firstUsableRejectsOffScreenPoint() {
        let point = CGRect(x: -500, y: 10, width: 0, height: 0)
        let chosen = CaretPlacement.firstUsable([point], screenFrames: screens)
        #expect(chosen == nil)
    }

    @Test("firstUsable pass 1 beats pass 2 regardless of order")
    func firstUsablePass1BeatsPass2() {
        let point = CGRect(x: 0, y: 10, width: 0, height: 0)
        let normalRect = CGRect(x: 400, y: 400, width: 0, height: 16)
        let chosen = CaretPlacement.firstUsable([point, normalRect], screenFrames: screens)
        #expect(chosen == normalRect)
    }

    @Test("isUsablePoint is true for (0,10) and false for (0,0)")
    func isUsablePointChecks() {
        #expect(CaretPlacement.isUsablePoint(CGRect(x: 0, y: 10, width: 0, height: 0), screenFrames: screens))
        #expect(!CaretPlacement.isUsablePoint(CGRect(x: 0, y: 0, width: 0, height: 0), screenFrames: screens))
    }

    @Test("clampedOrigin leaves an origin fully inside the frame unchanged")
    func clampedOriginInsideUnchanged() {
        let origin = CaretPlacement.clampedOrigin(
            CGPoint(x: 100, y: 200),
            size: CGSize(width: 72, height: 36),
            visibleFrame: CGRect(x: 0, y: 0, width: 1000, height: 700)
        )
        #expect(origin == CGPoint(x: 100, y: 200))
    }

    @Test("clampedOrigin clamps beyond right/top edges to maxX-width / maxY-height")
    func clampedOriginClampsRightTop() {
        let origin = CaretPlacement.clampedOrigin(
            CGPoint(x: 2000, y: 2000),
            size: CGSize(width: 72, height: 36),
            visibleFrame: CGRect(x: 0, y: 0, width: 1000, height: 700)
        )
        #expect(origin == CGPoint(x: 1000 - 72, y: 700 - 36))
    }

    @Test("clampedOrigin clamps beyond left/bottom edges to minX / minY")
    func clampedOriginClampsLeftBottom() {
        let origin = CaretPlacement.clampedOrigin(
            CGPoint(x: -500, y: -500),
            size: CGSize(width: 72, height: 36),
            visibleFrame: CGRect(x: 10, y: 20, width: 1000, height: 700)
        )
        #expect(origin == CGPoint(x: 10, y: 20))
    }
}
