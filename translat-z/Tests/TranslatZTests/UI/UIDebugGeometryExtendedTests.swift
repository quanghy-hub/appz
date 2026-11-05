import CoreGraphics
@testable import TranslatZ
import XCTest

final class UIDebugGeometryExtendedTests: XCTestCase {
    func testFittedImageRectZeroOrNegativeInputs() {
        let zeroBounds = CGRect.zero
        let normalSize = CGSize(width: 100, height: 100)
        XCTAssertEqual(UIDebugGeometry.fittedImageRect(imageSize: normalSize, bounds: zeroBounds), .zero)

        let normalBounds = CGRect(x: 0, y: 0, width: 200, height: 200)
        let zeroSize = CGSize.zero
        XCTAssertEqual(UIDebugGeometry.fittedImageRect(imageSize: zeroSize, bounds: normalBounds), .zero)

        let zeroWidthBounds = CGRect(x: 0, y: 0, width: 0, height: 100)
        XCTAssertEqual(UIDebugGeometry.fittedImageRect(imageSize: normalSize, bounds: zeroWidthBounds), .zero)

        let zeroHeightBounds = CGRect(x: 0, y: 0, width: 100, height: 0)
        XCTAssertEqual(UIDebugGeometry.fittedImageRect(imageSize: normalSize, bounds: zeroHeightBounds), .zero)

        let negativeSize = CGSize(width: -10, height: 50)
        XCTAssertEqual(UIDebugGeometry.fittedImageRect(imageSize: negativeSize, bounds: normalBounds), .zero)
    }

    func testNormalizedRectZeroOrNegativeImageRect() {
        let zeroRect = CGRect.zero
        let norm = UIDebugGeometry.normalizedRect(
            from: CGPoint(x: 10, y: 10),
            to: CGPoint(x: 20, y: 20),
            in: zeroRect
        )
        XCTAssertEqual(norm, .zero)

        let zeroWidthRect = CGRect(x: 0, y: 0, width: 0, height: 100)
        let normZeroWidth = UIDebugGeometry.normalizedRect(
            from: CGPoint(x: 10, y: 10),
            to: CGPoint(x: 20, y: 20),
            in: zeroWidthRect
        )
        XCTAssertEqual(normZeroWidth, .zero)
    }

    func testDenormalized() {
        let imageRect = CGRect(x: 50, y: 50, width: 200, height: 100)
        let normalized = CGRect(x: 0.25, y: 0.5, width: 0.5, height: 0.25)
        let denorm = UIDebugGeometry.denormalized(normalized, in: imageRect)

        XCTAssertEqual(denorm.origin.x, 50 + 0.25 * 200, accuracy: 0.001) // 100
        XCTAssertEqual(denorm.origin.y, 50 + 0.5 * 100, accuracy: 0.001) // 100
        XCTAssertEqual(denorm.width, 0.5 * 200, accuracy: 0.001) // 100
        XCTAssertEqual(denorm.height, 0.25 * 100, accuracy: 0.001) // 25
    }

    func testClamped() {
        let rect = CGRect(x: 10, y: 20, width: 100, height: 100) // x: 10...110, y: 20...120

        // Point inside
        let inside = CGPoint(x: 50, y: 60)
        XCTAssertEqual(UIDebugGeometry.clamped(inside, to: rect), inside)

        // Point below minX and minY
        let below = CGPoint(x: 0, y: 5)
        XCTAssertEqual(UIDebugGeometry.clamped(below, to: rect), CGPoint(x: 10, y: 20))

        // Point above maxX and maxY
        let above = CGPoint(x: 150, y: 200)
        XCTAssertEqual(UIDebugGeometry.clamped(above, to: rect), CGPoint(x: 110, y: 120))
    }
}
