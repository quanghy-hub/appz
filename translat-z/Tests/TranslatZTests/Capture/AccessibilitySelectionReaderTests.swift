import AppKit
import ApplicationServices
@testable import TranslatZ
import XCTest

@MainActor
final class AccessibilitySelectionReaderTests: XCTestCase {
    private final class FakeAccessibilityElement: AccessibilityElementProtocol, @unchecked Sendable {
        var timeoutSet: Float?
        var focusedElement: (any AccessibilityElementProtocol)?
        var selectedTextValue: String?
        var selectedRangeValue: CFRange?
        var stringValueResult: String?

        func setMessagingTimeout(_ timeout: Float) -> AXError {
            timeoutSet = timeout
            return .success
        }

        func copyFocusedElement() -> (any AccessibilityElementProtocol)? {
            focusedElement
        }

        func copySelectedText() -> String? {
            selectedTextValue
        }

        func copySelectedRange() -> CFRange? {
            selectedRangeValue
        }

        func copyValue() -> String? {
            stringValueResult
        }
    }

    private final class FakeAccessibilityClient: AccessibilityClientProtocol, @unchecked Sendable {
        var appElement: FakeAccessibilityElement?

        func applicationElement(for _: pid_t) -> (any AccessibilityElementProtocol)? {
            appElement
        }
    }

    func testSelectedTextDirectSuccessSetsTimeout() {
        let focused = FakeAccessibilityElement()
        focused.selectedTextValue = "Direct selection"
        focused.selectedRangeValue = CFRange(location: 0, length: 16)

        let app = FakeAccessibilityElement()
        app.focusedElement = focused

        let client = FakeAccessibilityClient()
        client.appElement = app

        let result = AccessibilitySelectionReader.captureSelectedText(
            requireSelectedRange: false,
            isAccessibilityGranted: true,
            processIdentifier: 1234,
            client: client
        )

        XCTAssertEqual(result?.text, "Direct selection")
        XCTAssertEqual(result?.processIdentifier, 1234)
        XCTAssertEqual(result?.selectedRangeLength, 16)
        XCTAssertEqual(app.timeoutSet, 0.25)
        XCTAssertEqual(focused.timeoutSet, 0.25)
    }

    func testFallbackToRangeAndValueWhenSelectedTextIsNil() {
        let focused = FakeAccessibilityElement()
        focused.selectedTextValue = nil
        focused.selectedRangeValue = CFRange(location: 7, length: 5)
        focused.stringValueResult = "Hello, world! Welcome"

        let app = FakeAccessibilityElement()
        app.focusedElement = focused

        let client = FakeAccessibilityClient()
        client.appElement = app

        let result = AccessibilitySelectionReader.captureSelectedText(
            requireSelectedRange: false,
            isAccessibilityGranted: true,
            processIdentifier: 5678,
            client: client
        )

        XCTAssertEqual(result?.text, "world")
        XCTAssertEqual(result?.selectedRangeLength, 5)
    }

    func testFallbackToRangeAndValueWhenSelectedTextIsWhitespace() {
        let focused = FakeAccessibilityElement()
        focused.selectedTextValue = "   \n  "
        focused.selectedRangeValue = CFRange(location: 0, length: 5)
        focused.stringValueResult = "Hello world"

        let app = FakeAccessibilityElement()
        app.focusedElement = focused

        let client = FakeAccessibilityClient()
        client.appElement = app

        let result = AccessibilitySelectionReader.captureSelectedText(
            requireSelectedRange: false,
            isAccessibilityGranted: true,
            processIdentifier: 5678,
            client: client
        )

        XCTAssertEqual(result?.text, "Hello")
        XCTAssertEqual(result?.selectedRangeLength, 5)
    }

    func testFallbackRejectsOutOfBoundsRange() {
        let focused = FakeAccessibilityElement()
        focused.selectedTextValue = nil
        focused.selectedRangeValue = CFRange(location: 20, length: 10)
        focused.stringValueResult = "Short"

        let app = FakeAccessibilityElement()
        app.focusedElement = focused

        let client = FakeAccessibilityClient()
        client.appElement = app

        let result = AccessibilitySelectionReader.captureSelectedText(
            requireSelectedRange: false,
            isAccessibilityGranted: true,
            processIdentifier: 5678,
            client: client
        )

        XCTAssertNil(result)
    }

    func testRequireSelectedRangeRejectsZeroOrMissingRange() {
        let focused = FakeAccessibilityElement()
        focused.selectedTextValue = "Some text"
        focused.selectedRangeValue = CFRange(location: 0, length: 0)

        let app = FakeAccessibilityElement()
        app.focusedElement = focused

        let client = FakeAccessibilityClient()
        client.appElement = app

        let resultZero = AccessibilitySelectionReader.captureSelectedText(
            requireSelectedRange: true,
            isAccessibilityGranted: true,
            processIdentifier: 9999,
            client: client
        )
        XCTAssertNil(resultZero)

        focused.selectedRangeValue = nil
        let resultNil = AccessibilitySelectionReader.captureSelectedText(
            requireSelectedRange: true,
            isAccessibilityGranted: true,
            processIdentifier: 9999,
            client: client
        )
        XCTAssertNil(resultNil)
    }

    func testPermissionNotGrantedReturnsNil() {
        let client = FakeAccessibilityClient()
        let result = AccessibilitySelectionReader.captureSelectedText(
            requireSelectedRange: false,
            isAccessibilityGranted: false,
            processIdentifier: 1111,
            client: client
        )
        XCTAssertNil(result)
    }

    func testMissingAppElementReturnsNil() {
        let client = FakeAccessibilityClient()
        client.appElement = nil
        let result = AccessibilitySelectionReader.captureSelectedText(
            requireSelectedRange: false,
            isAccessibilityGranted: true,
            processIdentifier: 1111,
            client: client
        )
        XCTAssertNil(result)
    }

    func testMissingFocusedElementReturnsNil() {
        let app = FakeAccessibilityElement()
        app.focusedElement = nil
        let client = FakeAccessibilityClient()
        client.appElement = app

        let result = AccessibilitySelectionReader.captureSelectedText(
            requireSelectedRange: false,
            isAccessibilityGranted: true,
            processIdentifier: 1111,
            client: client
        )
        XCTAssertNil(result)
    }

    func testRealAccessibilityClientAndElementInstantiation() {
        let realClient = RealAccessibilityClient()
        let currentPid = ProcessInfo.processInfo.processIdentifier
        let appElement = realClient.applicationElement(for: currentPid)
        XCTAssertNotNil(appElement)
        let timeoutStatus = appElement?.setMessagingTimeout(0.25)
        XCTAssertNotNil(timeoutStatus)
        _ = appElement?.copyFocusedElement()
        _ = appElement?.copySelectedText()
        _ = appElement?.copySelectedRange()
        _ = appElement?.copyValue()
    }
}
