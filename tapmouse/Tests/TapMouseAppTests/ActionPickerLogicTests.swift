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

    func testValidPickerClickedRowIgnoresEmptySpaceClick() {
        XCTAssertNil(validPickerClickedRow(-1, totalRows: 5))
        XCTAssertEqual(validPickerClickedRow(0, totalRows: 5), 0)
        XCTAssertEqual(validPickerClickedRow(4, totalRows: 5), 4)
        XCTAssertNil(validPickerClickedRow(5, totalRows: 5))
        XCTAssertNil(validPickerClickedRow(0, totalRows: 0))
    }

    func testActionPickerTableCellReusesView() {
        let controller = ActionPickerContentController { _ in }
        _ = controller.view
        let scroll = controller.view.subviews.compactMap { $0 as? NSStackView }.first?
            .arrangedSubviews.compactMap { $0 as? NSScrollView }.first
        guard let tableView = scroll?.documentView as? NSTableView,
              let col = tableView.tableColumns.first
        else {
            XCTFail("TableView not found")
            return
        }

        let firstView = controller.tableView(tableView, viewFor: col, row: 0) as? NSTableCellView
        XCTAssertNotNil(firstView)
        XCTAssertNotNil(firstView?.textField)
        XCTAssertEqual(firstView?.textField?.stringValue, controller.filteredDefinitions.first?.name)

        // Rendering the same column should reuse or properly format
        let secondView = controller.tableView(tableView, viewFor: col, row: 0) as? NSTableCellView
        XCTAssertNotNil(secondView)
        XCTAssertEqual(secondView?.textField?.stringValue, controller.filteredDefinitions.first?.name)
    }
}
