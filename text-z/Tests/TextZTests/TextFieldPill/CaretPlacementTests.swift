import CoreGraphics
import Testing

/// Pure placement/conversion math for `CaretPlacement`: no live AX involved.
@Suite("CaretPlacement")
struct CaretPlacementTests {
    private let visibleFrame = CGRect(x: 0, y: 0, width: 1000, height: 700)
    private let pillSize = CGSize(width: 72, height: 36)

    @Test("Mid-screen caret: pill below the caret, right-aligned to the caret")
    func belowCaretMidScreen() {
        // Caret right edge x=420, top y=400.
        let caret = CGRect(x: 400, y: 400, width: 20, height: 16)
        let origin = CaretPlacement.pillOrigin(
            caretRect: caret,
            pillSize: pillSize,
            visibleFrame: visibleFrame
        )
        #expect(origin.x == CGFloat(420 - 72))
        #expect(origin.y == CGFloat(400 - 4 - 36))
    }

    @Test("Caret near the bottom: pill goes above the caret")
    func aboveCaretNearBottom() {
        let caret = CGRect(x: 400, y: 10, width: 20, height: 16)
        let origin = CaretPlacement.pillOrigin(
            caretRect: caret,
            pillSize: pillSize,
            visibleFrame: visibleFrame
        )
        #expect(origin.x == CGFloat(420 - 72))
        #expect(origin.y == caret.maxY + 4)
    }

    @Test("Caret near the right edge: pill is clamped inside the visible frame")
    func clampedAtRightEdge() {
        // Caret right edge beyond the frame's right edge.
        let caret = CGRect(x: 990, y: 400, width: 20, height: 16)
        let origin = CaretPlacement.pillOrigin(
            caretRect: caret,
            pillSize: pillSize,
            visibleFrame: visibleFrame
        )
        #expect(origin.x == visibleFrame.maxX - pillSize.width)
        #expect(origin.x + pillSize.width <= visibleFrame.maxX)
        #expect(origin.y >= visibleFrame.minY)
    }

    @Test("Pill larger offsets still clamp on every edge")
    func clampedAtLeftEdge() {
        let caret = CGRect(x: 0, y: 400, width: 4, height: 16)
        let origin = CaretPlacement.pillOrigin(
            caretRect: caret,
            pillSize: pillSize,
            visibleFrame: visibleFrame
        )
        #expect(origin.x == visibleFrame.minX)
    }

    @Test("AX to AppKit conversion flips Y around the primary screen height")
    func convertsAXRectToAppKit() {
        // AX: 100pt from the top of a 800pt-tall primary screen, height 20.
        let axRect = CGRect(x: 50, y: 100, width: 2, height: 20)
        let appKit = CaretPlacement.appKitRect(fromAXRect: axRect, primaryScreenHeight: 800)
        #expect(appKit.origin.x == 50)
        #expect(appKit.width == 2)
        #expect(appKit.height == 20)
        #expect(appKit.minY == CGFloat(800 - 120))
        #expect(appKit.maxY == CGFloat(800 - 100))
    }
}
