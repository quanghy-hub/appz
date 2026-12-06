import AppKit
import AppzClipboard
import AppzTranslation
import XCTest

// MARK: - PanelWindowManagerClipboardHistoryTests

@MainActor
final class PanelWindowManagerClipboardHistoryTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!
    private var pwm: PanelWindowManager!
    private var store: ClipboardHistoryStore!
    private var clipboardMgr: ClipboardManager!

    override func setUp() async throws {
        try await super.setUp()
        suiteName = "test.pwm.clip.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!
        let backend = InMemorySecretBackend()
        let credStore = TranslationCredentialStore(service: suiteName, backend: backend)
        let launchCtl = MockLaunchAtLoginController()
        let settings = AppSettings(defaults: defaults, credentialStore: credStore, launchAtLogin: launchCtl)
        let mgr = TranslationManager(defaults: defaults, credentialStore: credStore, engines: [])
        pwm = PanelWindowManager(manager: mgr, appSettings: settings)

        // Build an in-memory ClipboardHistoryStore using a temp directory
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("test_clip_\(UUID().uuidString)")
        store = ClipboardHistoryStore(storageDirectory: tempDir)
        clipboardMgr = ClipboardManager()
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        pwm = nil
        store = nil
        clipboardMgr = nil
        super.tearDown()
    }

    // MARK: showClipboardHistoryPanel – basic show

    func testShowClipboardHistoryPanelCreatesPanel() {
        XCTAssertNil(pwm.clipboardPanel)
        pwm.showClipboardHistoryPanel(store: store, clipboardManager: clipboardMgr, pasteTargetProcessIdentifier: nil)
        XCTAssertNotNil(pwm.clipboardPanel)
    }

    func testShowClipboardHistoryPanelMakesPanelVisible() {
        pwm.showClipboardHistoryPanel(store: store, clipboardManager: clipboardMgr, pasteTargetProcessIdentifier: nil)
        // Allow the DispatchQueue.main.async finish() to run
        let exp = expectation(description: "finish fires")
        DispatchQueue.main.async { exp.fulfill() }
        waitForExpectations(timeout: 0.5)
        XCTAssertTrue(pwm.clipboardPanel?.isVisible ?? false)
    }

    // MARK: Toggle state machine

    func testToggleHidesVisiblePanel() {
        // Show first
        pwm.showClipboardHistoryPanel(store: store, clipboardManager: clipboardMgr, pasteTargetProcessIdentifier: nil)
        let exp1 = expectation(description: "first finish")
        DispatchQueue.main.async { exp1.fulfill() }
        waitForExpectations(timeout: 0.5)

        XCTAssertTrue(pwm.clipboardPanel?.isVisible ?? false)

        // Toggle again: should hide
        pwm.showClipboardHistoryPanel(store: store, clipboardManager: clipboardMgr, pasteTargetProcessIdentifier: nil)
        let exp2 = expectation(description: "second finish")
        DispatchQueue.main.async { exp2.fulfill() }
        waitForExpectations(timeout: 0.5)

        XCTAssertFalse(pwm.clipboardPanel?.isVisible ?? true)
    }

    func testToggleRejectsWhileTransitioning() {
        // Manually set isTransitioning by calling beginToggle but NOT finishing
        let action1 = pwm.clipboardPanelToggleState.beginToggle(isVisible: false)
        XCTAssertNotNil(action1) // first call succeeds
        let action2 = pwm.clipboardPanelToggleState.beginToggle(isVisible: false)
        XCTAssertNil(action2) // second call blocked (still transitioning)
    }

    func testToggleAllowedAfterFinish() {
        let action1 = pwm.clipboardPanelToggleState.beginToggle(isVisible: false)
        XCTAssertEqual(action1, .show)
        pwm.clipboardPanelToggleState.finish()
        let action2 = pwm.clipboardPanelToggleState.beginToggle(isVisible: true)
        XCTAssertEqual(action2, .hide)
    }

    func testIsTransitioningResetAfterShow() {
        pwm.showClipboardHistoryPanel(store: store, clipboardManager: clipboardMgr, pasteTargetProcessIdentifier: nil)
        // After the deferred finish() runs on main queue, isTransitioning is false
        let exp = expectation(description: "finish")
        DispatchQueue.main.async { exp.fulfill() }
        waitForExpectations(timeout: 0.5)
        // Should now accept another toggle
        let action = pwm.clipboardPanelToggleState.beginToggle(isVisible: true)
        XCTAssertEqual(action, .hide)
    }

    // MARK: Panel reuse vs creation

    func testShowClipboardHistoryReusesPanelOnSecondShow() {
        pwm.showClipboardHistoryPanel(store: store, clipboardManager: clipboardMgr, pasteTargetProcessIdentifier: nil)
        let exp1 = expectation(description: "finish 1")
        DispatchQueue.main.async { exp1.fulfill() }
        waitForExpectations(timeout: 0.5)
        let first = pwm.clipboardPanel

        // Hide it
        pwm.showClipboardHistoryPanel(store: store, clipboardManager: clipboardMgr, pasteTargetProcessIdentifier: nil)
        let exp2 = expectation(description: "finish 2")
        DispatchQueue.main.async { exp2.fulfill() }
        waitForExpectations(timeout: 0.5)

        // Show again
        pwm.showClipboardHistoryPanel(store: store, clipboardManager: clipboardMgr, pasteTargetProcessIdentifier: nil)
        let exp3 = expectation(description: "finish 3")
        DispatchQueue.main.async { exp3.fulfill() }
        waitForExpectations(timeout: 0.5)
        let second = pwm.clipboardPanel

        // Same panel object is reused
        XCTAssertTrue(first === second)
    }

    // MARK: Hide hides the action panel

    func testShowClipboardHistoryHidesActionPanel() {
        // Create an action panel
        let selection = CapturedSelection(kind: .text("hi"), sourceProcessIdentifier: nil)
        pwm.showActionPanel(for: selection)
        let actionPanel = pwm.actionPanel
        XCTAssertNotNil(actionPanel)

        // Show clipboard panel
        pwm.showClipboardHistoryPanel(store: store, clipboardManager: clipboardMgr, pasteTargetProcessIdentifier: nil)
        let exp = expectation(description: "finish")
        DispatchQueue.main.async { exp.fulfill() }
        waitForExpectations(timeout: 0.5)

        XCTAssertFalse(actionPanel?.isVisible ?? true)
    }

    func testShowClipboardHistoryHidesSettingsWindow() {
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 100, height: 100),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        win.makeKeyAndOrderFront(nil)
        pwm.settingsWindow = win

        pwm.showClipboardHistoryPanel(store: store, clipboardManager: clipboardMgr, pasteTargetProcessIdentifier: nil)
        let exp = expectation(description: "finish")
        DispatchQueue.main.async { exp.fulfill() }
        waitForExpectations(timeout: 0.5)

        XCTAssertFalse(win.isVisible)
    }

    // MARK: clipboardPanelFrameNearMouse uses defaults

    func testClipboardPanelFrameUsesDefaultSizeWhenNoSaved() {
        pwm.showClipboardHistoryPanel(store: store, clipboardManager: clipboardMgr, pasteTargetProcessIdentifier: nil)
        let exp = expectation(description: "finish")
        DispatchQueue.main.async { exp.fulfill() }
        waitForExpectations(timeout: 0.5)
        // Panel should have been given a valid frame
        let frame = pwm.clipboardPanel?.frame ?? .zero
        XCTAssertGreaterThan(frame.width, 0)
        XCTAssertGreaterThan(frame.height, 0)
    }

    func testClipboardPanelFrameUsesSavedSize() {
        // clipboardPanelFrameNearMouse reads UserDefaults.standard; write and restore.
        let wKey = "clipboardPanelWidth"
        let hKey = "clipboardPanelHeight"
        let prevW = UserDefaults.standard.double(forKey: wKey)
        let prevH = UserDefaults.standard.double(forKey: hKey)
        UserDefaults.standard.set(Double(600), forKey: wKey)
        UserDefaults.standard.set(Double(700), forKey: hKey)
        defer {
            UserDefaults.standard.set(prevW, forKey: wKey)
            UserDefaults.standard.set(prevH, forKey: hKey)
        }

        pwm.showClipboardHistoryPanel(store: store, clipboardManager: clipboardMgr, pasteTargetProcessIdentifier: nil)
        let exp = expectation(description: "finish")
        DispatchQueue.main.async { exp.fulfill() }
        waitForExpectations(timeout: 0.5)

        let frame = pwm.clipboardPanel?.frame ?? .zero
        XCTAssertEqual(frame.width, 600, accuracy: 1)
        XCTAssertEqual(frame.height, 700, accuracy: 1)
    }
}
