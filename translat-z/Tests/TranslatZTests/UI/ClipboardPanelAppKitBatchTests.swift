import AppKit
import AppzClipboard
import SwiftUI
import XCTest

@MainActor
final class ClipboardPanelAppKitBatchTests: XCTestCase {
    private var tempDirectory: URL!
    private var suiteName: String!
    private var defaults: UserDefaults!
    private var store: ClipboardHistoryStore!
    private var clipboardManager: ClipboardManager!
    private var appSettings: AppSettings!
    private var panel: ClipboardPanel!
    private var dummyImage: NSImage!
    private var testPasteboard: NSPasteboard!
    private var panelState: ClipboardPanelState!

    override func setUp() {
        super.setUp()
        tempDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("translatz-batch-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tempDirectory, withIntermediateDirectories: true)

        suiteName = "test.clipboard.batch.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!

        store = ClipboardHistoryStore(limit: 10, storageDirectory: tempDirectory)
        testPasteboard = NSPasteboard(name: NSPasteboard.Name("test.batch.\(UUID().uuidString)"))
        clipboardManager = ClipboardManager(pasteboard: testPasteboard)
        appSettings = AppSettings(defaults: defaults)
        panelState = ClipboardPanelState()

        panel = ClipboardPanel(
            contentRect: NSRect(x: 100, y: 100, width: 400, height: 400),
            store: store,
            clipboardManager: clipboardManager,
            appSettings: appSettings,
            pasteTargetProcessIdentifier: 4321
        )

        dummyImage = TestHelpers.makePNGImage()
    }

    override func tearDown() {
        panel?.orderOut(nil)
        panel = nil
        panelState = nil
        appSettings = nil
        clipboardManager = nil
        testPasteboard = nil
        store = nil
        defaults?.removePersistentDomain(forName: suiteName)
        defaults = nil
        try? FileManager.default.removeItem(at: tempDirectory)
        super.tearDown()
    }

    private func makeView() -> ClipboardPanelView {
        ClipboardPanelView(
            store: store,
            clipboardManager: clipboardManager,
            appSettings: appSettings,
            pasteTargetProcessIdentifier: 4321,
            panel: panel,
            state: panelState
        )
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
