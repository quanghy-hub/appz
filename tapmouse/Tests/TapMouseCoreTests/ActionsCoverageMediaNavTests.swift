import TapMouseCore
import XCTest

final class ActionsCoverageMediaNavTests: XCTestCase {
    func testMediaActions() {
        let context = RecordingActionContext()
        let action = MediaAction(
            id: "custom_media",
            name: "Custom Media",
            detail: "Custom Detail",
            mediaKeyCode: 99
        )
        XCTAssertEqual(action.definition.category, .media)
        XCTAssertEqual(action.definition.kind, .systemControl)
        XCTAssertTrue(action.definition.requiresAccessibility)
        XCTAssertNil(action.definition.defaultShortcut)
        XCTAssertTrue(action.execute(with: context))
        XCTAssertEqual(context.mediaKeys, [99])

        // Verify defaultMediaActions
        context.mediaKeys.removeAll()
        XCTAssertEqual(defaultMediaActions.count, 10)
        let expectedCodes: [Int32] = [16, 17, 18, 0, 1, 7, 2, 3, 21, 20]
        for act in defaultMediaActions {
            XCTAssertTrue(act.execute(with: context))
        }
        XCTAssertEqual(context.mediaKeys, expectedCodes)
    }

    func testNavigationActions() {
        let context = RecordingActionContext()
        let scroll = ScrollAction(
            id: "custom_scroll",
            name: "Custom Scroll",
            detail: "Detail",
            direction: 5
        )
        XCTAssertEqual(scroll.definition.category, .navigation)
        XCTAssertTrue(scroll.execute(with: context))
        XCTAssertEqual(context.scrolls.count, 1)
        XCTAssertEqual(context.scrolls.first?.direction, 5)
        XCTAssertEqual(context.scrolls.first?.label, "Custom Scroll")

        // Verify defaultNavigationActions
        context.scrolls.removeAll()
        context.shortcuts.removeAll()
        XCTAssertEqual(defaultNavigationActions.count, 8)
        for act in defaultNavigationActions {
            XCTAssertEqual(act.definition.category, .navigation)
            XCTAssertTrue(act.execute(with: context))
        }
        // Exactly two scroll actions: left (-1) and right (1)
        XCTAssertEqual(context.scrolls.map(\.direction), [-1, 1])
        // The remaining 6 are PredefinedShortcutActions
        XCTAssertEqual(context.shortcuts.count, 6)
    }

    func testActionCatalog() {
        let primaryButtons = ActionCatalog.primaryButtons
        XCTAssertFalse(primaryButtons.isEmpty)
        for button in primaryButtons {
            XCTAssertTrue(button.canBeHoldComboPrimary)
        }
        for button in MouseButton.allCases where !button.canBeHoldComboPrimary {
            XCTAssertFalse(primaryButtons.contains(button))
        }
    }
}
