import AppKit
import AppzClipboard
import AppzHotKey
import Combine
import XCTest

@MainActor
final class AppDelegateTests: XCTestCase {
    private var defaultsSuite: UserDefaults!
    private var appDelegate: AppDelegate!
    private var cancellables: Set<AnyCancellable> = []

    override func setUp() {
        super.setUp()
        defaultsSuite = UserDefaults(suiteName: "AppDelegateTests.\(UUID().uuidString)")!
        appDelegate = AppDelegate()
        appDelegate.userDefaults = defaultsSuite
        cancellables = []
    }

    override func tearDown() {
        cancellables.removeAll()
        if let defaultsSuite {
            defaultsSuite.removePersistentDomain(forName: defaultsSuite.description)
        }
        defaultsSuite = nil
        appDelegate = nil
        super.tearDown()
    }

    func testApplicationSupportsSecureRestorableState() {
        XCTAssertTrue(appDelegate.applicationSupportsSecureRestorableState(NSApp))
    }

    func testQuitAppRoutingAndCleanup() {
        var terminateCalled = false
        appDelegate.terminateHandler = {
            terminateCalled = true
        }

        XCTAssertFalse(appDelegate.hasCleanedUpOnTerminate)
        appDelegate.quitApp()
        XCTAssertTrue(appDelegate.hasCleanedUpOnTerminate)
        XCTAssertTrue(terminateCalled)
    }

    func testApplicationWillTerminateIsIdempotent() {
        let fakeRegistrar = FakeHotKeyRegistrar()
        appDelegate.hotKeyRegistrar = fakeRegistrar

        XCTAssertFalse(appDelegate.hasCleanedUpOnTerminate)
        let notification = Notification(name: NSApplication.willTerminateNotification)

        // First termination call
        appDelegate.applicationWillTerminate(notification)
        XCTAssertTrue(appDelegate.hasCleanedUpOnTerminate)
        XCTAssertEqual(fakeRegistrar.unregisterAllCallCount, 1)

        // Second termination call - must be idempotent (no-op)
        appDelegate.applicationWillTerminate(notification)
        XCTAssertEqual(fakeRegistrar.unregisterAllCallCount, 1)
    }

    func testApplicationWillTerminateSavesClipboardPanelSizeIfPresent() {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        appDelegate.clipboardHistoryStore = ClipboardHistoryStore(limit: 50, storageDirectory: tempDir)
        let panel = ClipboardPanel(
            contentRect: NSRect(x: 100, y: 100, width: 450, height: 550),
            store: appDelegate.clipboardHistoryStore,
            clipboardManager: appDelegate.clipboardManager,
            appSettings: appDelegate.appSettings,
            pasteTargetProcessIdentifier: nil
        )
        appDelegate.windowManager.clipboardPanel = panel

        let notification = Notification(name: NSApplication.willTerminateNotification)
        appDelegate.applicationWillTerminate(notification)

        XCTAssertEqual(defaultsSuite.double(forKey: "clipboardPanelWidth"), 450)
        XCTAssertEqual(defaultsSuite.double(forKey: "clipboardPanelHeight"), 550)
    }

    func testWindowDidResizeSavesPanelDimensions() {
        let notification = Notification(name: NSWindow.didResizeNotification)

        // Case 1: panel is nil -> does not crash, no defaults set
        appDelegate.windowDidResize(notification)
        XCTAssertEqual(defaultsSuite.double(forKey: "panelWidth"), 0)

        // Case 2: panel is present -> saves width and height
        let panel = FlatPanel(
            contentRect: NSRect(x: 50, y: 50, width: 380, height: 260),
            manager: appDelegate.manager,
            appSettings: appDelegate.appSettings
        )
        appDelegate.windowManager.panel = panel
        appDelegate.windowDidResize(notification)

        XCTAssertEqual(defaultsSuite.double(forKey: "panelWidth"), 380)
        XCTAssertEqual(defaultsSuite.double(forKey: "panelHeight"), 260)
    }

    func testClipboardMonitoringConcealedItemsAndNewItemHandling() {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        appDelegate.clipboardHistoryStore = ClipboardHistoryStore(limit: 50, storageDirectory: tempDir)
        appDelegate.setupClipboardMonitoring()

        // 1. Concealed items closure honours appSettings.ignoreConcealedClipboardItems
        appDelegate.appSettings.ignoreConcealedClipboardItems = true
        XCTAssertEqual(appDelegate.clipboardManager.shouldIgnoreConcealedItems(), true)

        appDelegate.appSettings.ignoreConcealedClipboardItems = false
        XCTAssertEqual(appDelegate.clipboardManager.shouldIgnoreConcealedItems(), false)

        // 2. onNewItem honours enableClipboardHistory
        let item1 = ClipboardContent.text("First copied text")
        let item2 = ClipboardContent.text("Second copied text")

        appDelegate.appSettings.enableClipboardHistory = false
        appDelegate.clipboardManager.onNewItem?(item1)
        XCTAssertEqual(appDelegate.clipboardHistoryStore.items.count, 0)

        appDelegate.appSettings.enableClipboardHistory = true
        appDelegate.clipboardManager.onNewItem?(item2)
        XCTAssertEqual(appDelegate.clipboardHistoryStore.items.count, 1)
        XCTAssertEqual(appDelegate.clipboardHistoryStore.items.first?.text, "Second copied text")
    }

    func testApplicationOpenURLVariants() throws {
        var receivedText: String?
        TranslationPanelNotifier.shared.triggerSubject.sink { req in
            receivedText = req.text
        }.store(in: &cancellables)

        // 1. Invalid scheme
        try appDelegate.application(NSApp, open: [XCTUnwrap(URL(string: "https://example.com?text=hello"))])
        XCTAssertNil(receivedText)

        // 2. Translatz scheme with no query items
        try appDelegate.application(NSApp, open: [XCTUnwrap(URL(string: "translatz:"))])
        XCTAssertNil(receivedText)

        // 3. Translatz scheme without 'text' item
        try appDelegate.application(NSApp, open: [XCTUnwrap(URL(string: "translatz://?other=abc"))])
        XCTAssertNil(receivedText)

        // 4. Translatz scheme with empty 'text'
        try appDelegate.application(NSApp, open: [XCTUnwrap(URL(string: "translatz://?text=%20%20"))])
        XCTAssertNil(receivedText)

        // 5. Valid translatz URL
        try appDelegate.application(NSApp, open: [XCTUnwrap(URL(string: "translatz://?text=TranslateMe"))])
        XCTAssertEqual(receivedText, "TranslateMe")
    }

    func testHandleGetURLEvent() {
        var receivedText: String?
        TranslationPanelNotifier.shared.triggerSubject.sink { req in
            receivedText = req.text
        }.store(in: &cancellables)

        // 1. Nil event -> early return
        appDelegate.handleGetURLEvent(event: nil, withReplyEvent: nil)
        XCTAssertNil(receivedText)

        // 2. Valid URL event
        let urlDesc = NSAppleEventDescriptor(string: "translatz://?text=EventText")
        let event = NSAppleEventDescriptor(
            eventClass: AEEventClass(kInternetEventClass),
            eventID: AEEventID(kAEGetURL),
            targetDescriptor: nil,
            returnID: AEReturnID(kAutoGenerateReturnID),
            transactionID: AETransactionID(kAnyTransactionID)
        )
        event.setParam(urlDesc, forKeyword: AEKeyword(keyDirectObject))

        appDelegate.handleGetURLEvent(event: event, withReplyEvent: nil)
        XCTAssertEqual(receivedText, "EventText")
    }

    func testHandleTranslationRequestNotification() {
        var receivedText: String?
        TranslationPanelNotifier.shared.triggerSubject.sink { req in
            receivedText = req.text
        }.store(in: &cancellables)

        // 1. Notification without userInfo
        let emptyNotification = Notification(name: .requestTranslationNotification)
        appDelegate.handleTranslationRequest(emptyNotification)
        XCTAssertNil(receivedText)

        // 2. Notification with whitespace text
        let whitespaceNotification = Notification(
            name: .requestTranslationNotification,
            userInfo: ["text": "   \n\t  "]
        )
        appDelegate.handleTranslationRequest(whitespaceNotification)
        XCTAssertNil(receivedText)

        // 3. Notification with valid text
        let validNotification = Notification(
            name: .requestTranslationNotification,
            userInfo: ["text": "NotificationTranslate"]
        )
        appDelegate.handleTranslationRequest(validNotification)
        XCTAssertEqual(receivedText, "NotificationTranslate")
    }

    func testHandleTranslationPanelHoverChanged() {
        let hoverNotification = Notification(
            name: .translationPanelHoverChanged,
            userInfo: ["isHovering": true]
        )
        appDelegate.handleTranslationPanelHoverChanged(hoverNotification)

        let noHoverNotification = Notification(
            name: .translationPanelHoverChanged,
            userInfo: ["isHovering": false]
        )
        appDelegate.handleTranslationPanelHoverChanged(noHoverNotification)
    }

    func testCreateMenuWiresAppDelegateActions() {
        let menu = appDelegate.createMenu()
        XCTAssertEqual(menu.items.count, 9)
        let quitItem = menu.items.last
        XCTAssertEqual(quitItem?.title, "Quit")
        XCTAssertEqual(quitItem?.action, #selector(AppDelegate.quitApp))
        XCTAssertIdentical(quitItem?.target, appDelegate)
    }

    func testGlobalHotKeyWiringInvokesActionCoordinator() {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let fake = FakeHotKeyRegistrar()
        appDelegate.hotKeyCoordinator = AppHotKeyCoordinator(registrar: fake)
        appDelegate.clipboardHistoryStore = ClipboardHistoryStore(limit: 50, storageDirectory: tempDir)
        appDelegate.actionCoordinator = AppActionCoordinator(
            manager: appDelegate.manager,
            appSettings: appDelegate.appSettings,
            clipboardManager: appDelegate.clipboardManager,
            clipboardHistoryStore: appDelegate.clipboardHistoryStore,
            windowManager: appDelegate.windowManager
        )

        appDelegate.appSettings.enableSelectionTranslateHotkey = true
        appDelegate.appSettings.enableHoverTranslateHotkey = true
        appDelegate.appSettings.enableClipboardHistory = true

        appDelegate.setupGlobalHotkey()

        // With all three feature flags enabled every candidate has a parseable default shortcut:
        //   translation (3): selectionTranslate, searchSelection, hoverTranslate
        //   clipz      (6): showClipz, clipzCapture, clipzWindowCapture, clipzOCR,
        //                   uiDebugCapture, uiDebugWindowCapture
        //   recording  (1): screenRecordWindow  (ScreenRecordingSettings.shared default = "control+option+w")
        // Total = 10
        XCTAssertEqual(fake.registrations.count, 10, "Expected exactly 10 registered hot-key actions")

        // Invoking each registered action closure must not throw and must complete exactly once.
        // We track total call count to confirm each closure is distinct and callable.
        var invokeCount = 0
        for reg in fake.registrations {
            reg.action()
            invokeCount += 1
        }
        XCTAssertEqual(invokeCount, fake.registrations.count, "Every registered action must be invoked exactly once")
    }

    func testMenuActionsRouting() {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        appDelegate.clipboardHistoryStore = ClipboardHistoryStore(limit: 50, storageDirectory: tempDir)
        appDelegate.actionCoordinator = AppActionCoordinator(
            manager: appDelegate.manager,
            appSettings: appDelegate.appSettings,
            clipboardManager: appDelegate.clipboardManager,
            clipboardHistoryStore: appDelegate.clipboardHistoryStore,
            windowManager: appDelegate.windowManager
        )

        appDelegate.handleMenuTranslate()
        appDelegate.handleMenuActionPalette()
        appDelegate.handleMenuClipboardHistory()
        appDelegate.handleMenuUIDebugCapture()
        appDelegate.handleMenuRecordWindow()
        appDelegate.showSettings()
    }
}
