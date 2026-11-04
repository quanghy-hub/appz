import CoreGraphics
@testable import TapMouseCore
import XCTest

final class WindowFrameMathTests: XCTestCase {
    private let primaryHeight: CGFloat = 900
    private let primaryFrame = CGRect(x: 0, y: 0, width: 1440, height: 900)
    /// Cocoa visibleFrame: Dock height 70 (y: 0..70), menu bar height 24 (y: 876..900) -> visibleFrame: y 70, height 806
    private let primaryVisibleFrame = CGRect(x: 0, y: 70, width: 1440, height: 806)

    func testTopHalfStartsAtMenuBarBottomInAXCoordinatesAndBottomHalfIsLower() {
        let currentWindowCocoa = CGRect(x: 100, y: 100, width: 600, height: 400)

        // Arrange topHalf
        let topHalfCocoa = WindowFrameMath.arrangedFrame(
            current: currentWindowCocoa,
            visibleFrame: primaryVisibleFrame,
            arrangement: .topHalf
        )
        let topHalfAX = WindowFrameMath.cocoaToAx(topHalfCocoa, primaryScreenHeight: primaryHeight)

        // Top edge of topHalf in AX coordinates must start at y = 24 (menu bar bottom)
        XCTAssertEqual(topHalfAX.origin.y, 24, "topHalf in AX coordinates must start at menu bar bottom (y = 24)")
        XCTAssertEqual(topHalfAX.height, 403)
        XCTAssertEqual(topHalfAX.width, 1440)

        // Arrange bottomHalf
        let bottomHalfCocoa = WindowFrameMath.arrangedFrame(
            current: currentWindowCocoa,
            visibleFrame: primaryVisibleFrame,
            arrangement: .bottomHalf
        )
        let bottomHalfAX = WindowFrameMath.cocoaToAx(bottomHalfCocoa, primaryScreenHeight: primaryHeight)

        // bottomHalf in AX coordinates must start at y = 427 (lower on screen, i.e. larger AX y)
        XCTAssertEqual(bottomHalfAX.origin.y, 427, "bottomHalf in AX coordinates must start at y = 427")
        XCTAssertGreaterThan(bottomHalfAX.origin.y, topHalfAX.origin.y, "bottomHalf must start lower on screen than topHalf in AX coordinates")
        XCTAssertEqual(bottomHalfAX.height, 403)
        XCTAssertEqual(bottomHalfAX.width, 1440)
    }

    func testLeftRightMaximizeCenterUnchangedInXAndSize() {
        let currentWindowCocoa = CGRect(x: 100, y: 100, width: 600, height: 400)

        // leftHalf
        let leftHalfCocoa = WindowFrameMath.arrangedFrame(
            current: currentWindowCocoa,
            visibleFrame: primaryVisibleFrame,
            arrangement: .leftHalf
        )
        let leftHalfAX = WindowFrameMath.cocoaToAx(leftHalfCocoa, primaryScreenHeight: primaryHeight)
        XCTAssertEqual(leftHalfAX.origin.x, 0)
        XCTAssertEqual(leftHalfAX.width, 720)
        XCTAssertEqual(leftHalfAX.height, 806)
        XCTAssertEqual(leftHalfAX.origin.y, 24)

        // rightHalf
        let rightHalfCocoa = WindowFrameMath.arrangedFrame(
            current: currentWindowCocoa,
            visibleFrame: primaryVisibleFrame,
            arrangement: .rightHalf
        )
        let rightHalfAX = WindowFrameMath.cocoaToAx(rightHalfCocoa, primaryScreenHeight: primaryHeight)
        XCTAssertEqual(rightHalfAX.origin.x, 720)
        XCTAssertEqual(rightHalfAX.width, 720)
        XCTAssertEqual(rightHalfAX.height, 806)
        XCTAssertEqual(rightHalfAX.origin.y, 24)

        // maximize
        let maximizeCocoa = WindowFrameMath.arrangedFrame(
            current: currentWindowCocoa,
            visibleFrame: primaryVisibleFrame,
            arrangement: .maximize
        )
        let maximizeAX = WindowFrameMath.cocoaToAx(maximizeCocoa, primaryScreenHeight: primaryHeight)
        XCTAssertEqual(maximizeAX.origin.x, 0)
        XCTAssertEqual(maximizeAX.origin.y, 24)
        XCTAssertEqual(maximizeAX.width, 1440)
        XCTAssertEqual(maximizeAX.height, 806)

        // center
        let centerCocoa = WindowFrameMath.arrangedFrame(
            current: currentWindowCocoa,
            visibleFrame: primaryVisibleFrame,
            arrangement: .center
        )
        let centerAX = WindowFrameMath.cocoaToAx(centerCocoa, primaryScreenHeight: primaryHeight)
        XCTAssertEqual(centerAX.width, 600)
        XCTAssertEqual(centerAX.height, 400)
        XCTAssertEqual(centerAX.origin.x, primaryVisibleFrame.midX - 300)
        // Center in Cocoa: y = 70 + 403 - 200 = 273. Center AX: 900 - (273 + 400) = 227.
        XCTAssertEqual(centerAX.origin.y, 227)
    }

    func testSecondaryDisplayAboveAndLeft() {
        // Display above primary (Cocoa frame y = 900)
        let displayAboveCocoa = CGRect(x: 0, y: 900, width: 1920, height: 1080)
        let displayAboveAX = WindowFrameMath.cocoaToAx(displayAboveCocoa, primaryScreenHeight: primaryHeight)
        // In AX coordinates, above primary (y < 0): maxY is 900 - 1980 = -1080
        XCTAssertEqual(displayAboveAX.origin.y, -1080)
        XCTAssertEqual(displayAboveAX.origin.x, 0)
        XCTAssertEqual(displayAboveAX.width, 1920)
        XCTAssertEqual(displayAboveAX.height, 1080)
        let backFromAbove = WindowFrameMath.axToCocoa(displayAboveAX, primaryScreenHeight: primaryHeight)
        XCTAssertEqual(backFromAbove, displayAboveCocoa)

        // Display left of primary (Cocoa frame x = -1920)
        let displayLeftCocoa = CGRect(x: -1920, y: 0, width: 1920, height: 1080)
        let displayLeftAX = WindowFrameMath.cocoaToAx(displayLeftCocoa, primaryScreenHeight: primaryHeight)
        XCTAssertEqual(displayLeftAX.origin.x, -1920)
        XCTAssertEqual(displayLeftAX.origin.y, 900 - 1080) // -180
        XCTAssertEqual(displayLeftAX.width, 1920)
        XCTAssertEqual(displayLeftAX.height, 1080)
        let backFromLeft = WindowFrameMath.axToCocoa(displayLeftAX, primaryScreenHeight: primaryHeight)
        XCTAssertEqual(backFromLeft, displayLeftCocoa)
    }

    func testConversionRoundTripIdentity() {
        let testRects = [
            CGRect(x: 0, y: 0, width: 1440, height: 900),
            CGRect(x: 50, y: 70, width: 500, height: 300),
            CGRect(x: -500, y: 950, width: 800, height: 600),
            CGRect(x: 1440, y: -200, width: 1920, height: 1080)
        ]

        for rect in testRects {
            let ax = WindowFrameMath.cocoaToAx(rect, primaryScreenHeight: primaryHeight)
            let roundTripCocoa = WindowFrameMath.axToCocoa(ax, primaryScreenHeight: primaryHeight)
            XCTAssertEqual(roundTripCocoa, rect)

            let roundTripAX = WindowFrameMath.cocoaToAx(roundTripCocoa, primaryScreenHeight: primaryHeight)
            XCTAssertEqual(roundTripAX, ax)
        }
    }

    func testScreenSelectionPicksLargerOverlap() {
        let primaryScreen = WindowFrameMath.Screen(
            frame: CGRect(x: 0, y: 0, width: 1440, height: 900),
            visibleFrame: CGRect(x: 0, y: 70, width: 1440, height: 806)
        )
        let secondaryScreen = WindowFrameMath.Screen(
            frame: CGRect(x: 1440, y: 0, width: 1920, height: 1080),
            visibleFrame: CGRect(x: 1440, y: 0, width: 1920, height: 1080)
        )
        let screens = [primaryScreen, secondaryScreen]

        // Window spanning boundary, but with 600px width on primary and 200px width on secondary
        // Cocoa frame: x = 840, width = 800 (840..1440 = 600 on primary, 1440..1640 = 200 on secondary)
        let mostlyPrimaryCocoa = CGRect(x: 840, y: 100, width: 800, height: 500)
        let mostlyPrimaryAX = WindowFrameMath.cocoaToAx(mostlyPrimaryCocoa, primaryScreenHeight: primaryHeight)
        let selected1 = WindowFrameMath.bestScreen(forAxFrame: mostlyPrimaryAX, screens: screens, primaryScreenHeight: primaryHeight)
        XCTAssertEqual(selected1, primaryScreen)

        // Window shifted right so that 200px on primary and 600px on secondary
        let mostlySecondaryCocoa = CGRect(x: 1240, y: 100, width: 800, height: 500)
        let mostlySecondaryAX = WindowFrameMath.cocoaToAx(mostlySecondaryCocoa, primaryScreenHeight: primaryHeight)
        let selected2 = WindowFrameMath.bestScreen(forAxFrame: mostlySecondaryAX, screens: screens, primaryScreenHeight: primaryHeight)
        XCTAssertEqual(selected2, secondaryScreen)

        // Window completely off-screen: nearest by center distance
        // Secondary screen center: (1440 + 960, 540) = (2400, 540)
        // Primary screen center: (720, 450)
        // Offscreen window at (3500, 500, 400, 300) is closer to secondary screen
        let offscreenCocoa = CGRect(x: 3500, y: 500, width: 400, height: 300)
        let offscreenAX = WindowFrameMath.cocoaToAx(offscreenCocoa, primaryScreenHeight: primaryHeight)
        let selectedOffscreen = WindowFrameMath.bestScreen(forAxFrame: offscreenAX, screens: screens, primaryScreenHeight: primaryHeight)
        XCTAssertEqual(selectedOffscreen, secondaryScreen)
    }

    func testResizeClampsToVisibleFrame() {
        let smallVisibleFrame = CGRect(x: 0, y: 0, width: 500, height: 400)
        let largeWindow = CGRect(x: 0, y: 0, width: 480, height: 380)

        // Scale by 1.15 would exceed 500x400
        let resizedLarger = WindowFrameMath.arrangedFrame(
            current: largeWindow,
            visibleFrame: smallVisibleFrame,
            arrangement: .resizeLarger
        )
        XCTAssertLessThanOrEqual(resizedLarger.width, smallVisibleFrame.width)
        XCTAssertLessThanOrEqual(resizedLarger.height, smallVisibleFrame.height)
        XCTAssertGreaterThanOrEqual(resizedLarger.minX, smallVisibleFrame.minX)
        XCTAssertGreaterThanOrEqual(resizedLarger.minY, smallVisibleFrame.minY)
        XCTAssertLessThanOrEqual(resizedLarger.maxX, smallVisibleFrame.maxX)
        XCTAssertLessThanOrEqual(resizedLarger.maxY, smallVisibleFrame.maxY)

        // Scale smaller respects minimums (320x220)
        let tinyWindow = CGRect(x: 50, y: 50, width: 330, height: 230)
        let resizedSmaller = WindowFrameMath.arrangedFrame(
            current: tinyWindow,
            visibleFrame: smallVisibleFrame,
            arrangement: .resizeSmaller
        )
        XCTAssertGreaterThanOrEqual(resizedSmaller.width, 320)
        XCTAssertGreaterThanOrEqual(resizedSmaller.height, 220)
    }
}
