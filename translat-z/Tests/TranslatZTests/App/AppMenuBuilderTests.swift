import AppKit
@testable import TranslatZ
import XCTest

@MainActor
final class FakeMenuTarget: NSObject {
    @objc func doTranslate() {}
    @objc func doActionPalette() {}
    @objc func doClipboardHistory() {}
    @objc func doUIDebugCapture() {}
    @objc func doRecordWindow() {}
    @objc func doPermissions() {}
    @objc func doSettings() {}
    @objc func doQuit() {}
}

@MainActor
final class AppMenuBuilderTests: XCTestCase {
    func testMakeMenuStructureAndProperties() {
        let fakeTarget = FakeMenuTarget()
        let actions = AppMenuActions(
            translate: #selector(FakeMenuTarget.doTranslate),
            actionPalette: #selector(FakeMenuTarget.doActionPalette),
            clipboardHistory: #selector(FakeMenuTarget.doClipboardHistory),
            uiDebugCapture: #selector(FakeMenuTarget.doUIDebugCapture),
            recordWindow: #selector(FakeMenuTarget.doRecordWindow),
            permissions: #selector(FakeMenuTarget.doPermissions),
            settings: #selector(FakeMenuTarget.doSettings),
            quit: #selector(FakeMenuTarget.doQuit)
        )

        let menu = AppMenuBuilder.makeMenu(target: fakeTarget, actions: actions)

        // 7 action items + 1 separator + 1 quit item = 9 items
        XCTAssertEqual(menu.items.count, 9)

        // Item 0: Quick Translate
        let item0 = menu.items[0]
        XCTAssertEqual(item0.title, "Quick Translate")
        XCTAssertEqual(item0.action, #selector(FakeMenuTarget.doTranslate))
        XCTAssertIdentical(item0.target, fakeTarget)
        XCTAssertEqual(item0.keyEquivalent, "")

        // Item 1: Action Panel
        let item1 = menu.items[1]
        XCTAssertEqual(item1.title, "Action Panel")
        XCTAssertEqual(item1.action, #selector(FakeMenuTarget.doActionPalette))
        XCTAssertIdentical(item1.target, fakeTarget)

        // Item 2: Clipz
        let item2 = menu.items[2]
        XCTAssertEqual(item2.title, "Clipz")
        XCTAssertEqual(item2.action, #selector(FakeMenuTarget.doClipboardHistory))
        XCTAssertIdentical(item2.target, fakeTarget)

        // Item 3: UI-debug item
        let item3 = menu.items[3]
        XCTAssertEqual(item3.title, UIDebugCaptureSource.region.menuTitle)
        XCTAssertEqual(item3.action, #selector(FakeMenuTarget.doUIDebugCapture))
        XCTAssertIdentical(item3.target, fakeTarget)

        // Item 4: Record Window
        let item4 = menu.items[4]
        XCTAssertEqual(item4.title, "Record Window")
        XCTAssertEqual(item4.action, #selector(FakeMenuTarget.doRecordWindow))
        XCTAssertIdentical(item4.target, fakeTarget)

        // Item 5: Permissions...
        let item5 = menu.items[5]
        XCTAssertEqual(item5.title, "Permissions...")
        XCTAssertEqual(item5.action, #selector(FakeMenuTarget.doPermissions))
        XCTAssertIdentical(item5.target, fakeTarget)

        // Item 6: Settings...
        let item6 = menu.items[6]
        XCTAssertEqual(item6.title, "Settings...")
        XCTAssertEqual(item6.action, #selector(FakeMenuTarget.doSettings))
        XCTAssertIdentical(item6.target, fakeTarget)

        // Item 7: Separator
        let item7 = menu.items[7]
        XCTAssertTrue(item7.isSeparatorItem)

        // Item 8: Quit
        let item8 = menu.items[8]
        XCTAssertEqual(item8.title, "Quit")
        XCTAssertEqual(item8.action, #selector(FakeMenuTarget.doQuit))
        XCTAssertIdentical(item8.target, fakeTarget)
        XCTAssertEqual(item8.keyEquivalent, "q")
    }
}
