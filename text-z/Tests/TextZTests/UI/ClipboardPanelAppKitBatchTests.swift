import AppKit
import AppzClipboard
import SwiftUI
import XCTest

@MainActor
final class ClipboardPanelAppKitBatchTests: XCTestCase {
    private var harness: ClipboardPanelHarness!
    private var tempDirectory: URL! { get { harness.tempDirectory } set { harness.tempDirectory = newValue } }
    private var suiteName: String! { get { harness.suiteName } set { harness.suiteName = newValue } }
    private var defaults: UserDefaults! { get { harness.defaults } set { harness.defaults = newValue } }
    private var store: ClipboardHistoryStore! { get { harness.store } set { harness.store = newValue } }
    private var clipboardManager: ClipboardManager! { get { harness.clipboardManager } set { harness.clipboardManager = newValue } }
    private var appSettings: AppSettings! { get { harness.appSettings } set { harness.appSettings = newValue } }
    private var panel: ClipboardPanel! { get { harness.panel } set { harness.panel = newValue } }
    private var panelState: ClipboardPanelState! { get { harness.panelState } set { harness.panelState = newValue } }
    private var dummyImage: NSImage! { get { harness.dummyImage } set { harness.dummyImage = newValue } }
    private var testPasteboard: NSPasteboard! { get { harness.testPasteboard } set { harness.testPasteboard = newValue } }

    override func setUp() {
        super.setUp()
        harness = ClipboardPanelHarness(label: "batch", pasteTargetProcessIdentifier: 4321)
    }

    override func tearDown() {
        harness.tearDown()
        harness = nil
        super.tearDown()
    }

    private func makeView() -> ClipboardPanelView {
        harness.makeView()
    }

    // MARK: - ClipboardPanelBatchPaste Tests

    func testActivatePasteTarget() {
        let view = makeView()
        var activatedPid: pid_t?

        view.activatePasteTarget(appActivator: { pid in
            activatedPid = pid
        })
        XCTAssertEqual(activatedPid, 4321)

        // With nil pid
        let nilPidView = ClipboardPanelView(
            store: store,
            clipboardManager: clipboardManager,
            appSettings: appSettings,
            pasteTargetProcessIdentifier: nil,
            panel: panel,
            state: panelState
        )
        activatedPid = nil
        nilPidView.activatePasteTarget(appActivator: { pid in
            activatedPid = pid
        })
        XCTAssertNil(activatedPid)
    }

    func testPasteSelectionEarlyReturnWhenPendingPasteItemIDSet() {
        let view = makeView()
        panelState.pendingPasteItemID = UUID()

        var pasted = false
        view.pasteSelection(pasteClipboard: { _ in
            pasted = true
        })

        XCTAssertFalse(pasted)
    }

    func testPasteSelectionEmptySelection() {
        let view = makeView()
        var pasted = false

        view.pasteSelection(pasteClipboard: { _ in
            pasted = true
        })

        XCTAssertFalse(pasted)
        XCTAssertNil(panelState.pendingPasteItemID)
    }

    func testPasteSelectionNonSequentialDirect() {
        let view = makeView()
        store.add(.text("Item 1"))
        store.add(.text("Item 2"))
        guard let item1 = store.items.first(where: { $0.preview == "Item 1" }),
              let item2 = store.items.first(where: { $0.preview == "Item 2" })
        else {
            XCTFail("Store items not added")
            return
        }

        panelState.selectedItemIDs = [item1.id, item2.id]
        var pastedPid: pid_t?

        view.pasteSelection(
            pasteClipboard: { pid in
                pastedPid = pid
            },
            delayExecution: { block in
                block() // execute synchronously
            }
        )

        XCTAssertEqual(pastedPid, 4321)
        XCTAssertTrue(panelState.selectedItemIDs.isEmpty)
        XCTAssertNil(panelState.pendingPasteItemID)
        // markUsed updates store.items (structs), not the captured item1/item2 locals.
        let storedItem1 = store.items.first(where: { $0.id == item1.id })
        let storedItem2 = store.items.first(where: { $0.id == item2.id })
        XCTAssertTrue(storedItem1?.lastUsedAt != nil || storedItem2?.lastUsedAt != nil)
    }

    func testPasteSelectionSequentialDelegation() {
        let view = makeView()
        store.add(.text("Text item"))
        store.add(.image(dummyImage, nil))
        store.waitForWriteToComplete()
        guard let item1 = store.items.first(where: { $0.preview == "Text item" }),
              let item2 = store.items.first(where: { $0.kind == .image })
        else {
            XCTFail("Store items not added")
            return
        }

        panelState.selectedItemIDs = [item1.id, item2.id]
        var sequentialPastedPairs: [(ClipboardHistoryItem, ClipboardContent)]?

        view.pasteSelection(sequentialPaster: { pairs in
            sequentialPastedPairs = pairs
        })

        XCTAssertEqual(sequentialPastedPairs?.count, 2)
    }

    func testPasteSequentiallyExecution() {
        let view = makeView()
        store.add(.text("Sequential 1"))
        store.add(.image(dummyImage, nil))
        store.waitForWriteToComplete()
        guard let item1 = store.items.first(where: { $0.preview == "Sequential 1" }),
              let item2 = store.items.first(where: { $0.kind == .image })
        else {
            XCTFail("Store items not added")
            return
        }

        panelState.selectedItemIDs = [item1.id, item2.id]
        panelState.pendingPasteItemID = item1.id

        var pasteCount = 0
        var activated = false

        let pairs: [(ClipboardHistoryItem, ClipboardContent)] = [
            (item1, .text("Sequential 1")),
            (item2, .image(dummyImage, nil))
        ]

        view.pasteSequentially(
            pairs,
            pasteSimulator: {
                pasteCount += 1
            },
            appActivator: { _ in
                activated = true
            },
            sleepNanos: { _ in
                // Zero delay in tests
            }
        )

        let done = TestHelpers.waitUntil {
            pasteCount == 2 && self.panelState.pendingPasteItemID == nil
        }
        XCTAssertTrue(done, "Sequential paste should complete")
        XCTAssertTrue(activated)
        XCTAssertEqual(pasteCount, 2)
        XCTAssertTrue(panelState.selectedItemIDs.isEmpty)
        XCTAssertNil(panelState.pendingPasteItemID)
    }
}
