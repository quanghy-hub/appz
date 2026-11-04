import AppKit
import AppzHotKey
import TapMouseCore
import XCTest

@MainActor
final class ActionPickerLogicTests: XCTestCase {
    func testTapMouseModifierMapping() {
        XCTAssertEqual(tapMouseModifier(from: .command), .command)
        XCTAssertEqual(tapMouseModifier(from: .control), .control)
        XCTAssertEqual(tapMouseModifier(from: .option), .option)
        XCTAssertEqual(tapMouseModifier(from: .shift), .shift)
        XCTAssertEqual(tapMouseModifier(from: .function), .function)

        let appzModifiers: [AppzKeyModifier] = [.control, .option, .shift, .command, .function]
        let expected: [KeyModifier] = [.control, .option, .shift, .command, .function]
        XCTAssertEqual(tapMouseModifiers(from: appzModifiers), expected)
    }

    func testSearchFieldDebounceDelaysReload() {
        let scheduler = ManualScheduler()
        let controller = ActionPickerContentController(scheduler: scheduler) { _ in }
        _ = controller.view

        // Initial load triggered reloadActions once
        XCTAssertEqual(controller.reloadCount, 1)

        let notification = Notification(name: NSControl.textDidChangeNotification, object: controller.searchField)

        // Type 3 characters quickly within 50 ms intervals
        controller.searchField.stringValue = "m"
        controller.controlTextDidChange(notification)
        scheduler.advance(by: 0.050)

        controller.searchField.stringValue = "mi"
        controller.controlTextDidChange(notification)
        scheduler.advance(by: 0.050)

        controller.searchField.stringValue = "mis"
        controller.controlTextDidChange(notification)

        // Should not have reloaded yet because 150 ms debounce hasn't completed
        XCTAssertEqual(controller.reloadCount, 1)

        // Advance 149 ms: still debouncing
        scheduler.advance(by: 0.149)
        XCTAssertEqual(controller.reloadCount, 1)

        // Advance 2 ms more: 151 ms passed since last change, reload should fire
        scheduler.advance(by: 0.002)
        XCTAssertEqual(controller.reloadCount, 2)
        XCTAssertFalse(controller.filteredDefinitions.isEmpty)
    }
}
