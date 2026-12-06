import AppzHotKey
import TapMouseCore
import XCTest

final class ActionsCoverageWindowTests: XCTestCase {
    func testWindowArrangements() {
        let arrangements: [WindowArrangement] = [
            .leftHalf, .rightHalf, .topHalf, .bottomHalf,
            .maximize, .center, .resizeLarger, .resizeSmaller
        ]
        for arr in arrangements {
            XCTAssertFalse(arr.rawValue.isEmpty)
        }
    }

    func testWindowManagementActionExecutionBranches() {
        let context = RecordingActionContext()
        let shortcut = AppzShortcut.tapMouse(modifiers: [.command], keyCode: 13, keyLabel: "W")

        // 1. axButton success
        context.clickButtonResult = true
        let axAction = WindowManagementAction(
            id: "test_ax_success",
            name: "Test AX",
            axButton: "AXCloseButton",
            fallbackShortcut: shortcut
        )
        XCTAssertTrue(axAction.execute(with: context))
        XCTAssertEqual(context.clickedButtons, ["AXCloseButton"])
        XCTAssertTrue(context.shortcuts.isEmpty)
        XCTAssertTrue(context.logs.contains(where: { $0.contains("AX UI API") }))

        // 2. axButton failure falls back to shortcut
        context.clickButtonResult = false
        context.clickedButtons.removeAll()
        context.logs.removeAll()
        XCTAssertTrue(axAction.execute(with: context))
        XCTAssertEqual(context.clickedButtons, ["AXCloseButton"])
        XCTAssertEqual(context.shortcuts, [shortcut])
        XCTAssertTrue(context.logs.contains(where: { $0.contains("falling back") }))

        // 3. axButton failure falls back to arrangement if no shortcut
        context.clickedButtons.removeAll()
        let axArrangementAction = WindowManagementAction(
            id: "test_ax_arr",
            name: "Test AX Arr",
            arrangement: .maximize,
            axButton: "AXFullScreenButton"
        )
        XCTAssertTrue(axArrangementAction.execute(with: context))
        XCTAssertEqual(context.windowArrangements, [.maximize])

        // 4. Pure arrangement
        let pureArr = WindowManagementAction(
            id: "test_pure_arr",
            name: "Pure Arr",
            arrangement: .leftHalf
        )
        XCTAssertTrue(pureArr.execute(with: context))
        XCTAssertTrue(context.windowArrangements.contains(.leftHalf))

        // 5. Pure shortcut
        context.shortcuts.removeAll()
        let pureSc = WindowManagementAction(
            id: "test_pure_sc",
            name: "Pure SC",
            fallbackShortcut: shortcut
        )
        XCTAssertTrue(pureSc.execute(with: context))
        XCTAssertEqual(context.shortcuts, [shortcut])

        // 6. Neither
        let emptyAction = WindowManagementAction(id: "empty", name: "Empty")
        XCTAssertFalse(emptyAction.execute(with: context))
    }

    func testDefaultWindowManagementActionsExecute() {
        let context = RecordingActionContext()
        XCTAssertFalse(defaultWindowManagementActions.isEmpty)

        for action in defaultWindowManagementActions {
            XCTAssertEqual(action.definition.category, .windowControl)
            XCTAssertTrue(action.definition.requiresAccessibility)
            XCTAssertTrue(action.execute(with: context))
        }
    }
}
