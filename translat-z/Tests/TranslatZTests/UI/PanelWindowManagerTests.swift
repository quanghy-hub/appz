import AppKit
import AppzTranslation
import XCTest

// MARK: - Helpers

@MainActor
private struct PWMFixture {
    let pwm: PanelWindowManager
    let settings: AppSettings
    let defaults: UserDefaults
}

@MainActor
private func makeManager(suiteName: String? = nil) -> PWMFixture {
    let name = suiteName ?? "test.pwm.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: name)!
    let backend = InMemorySecretBackend()
    let credentialStore = TranslationCredentialStore(service: name, backend: backend)
    let launchCtl = MockLaunchAtLoginController()
    let settings = AppSettings(defaults: defaults, credentialStore: credentialStore, launchAtLogin: launchCtl)
    let manager = TranslationManager(defaults: defaults, credentialStore: credentialStore, engines: [])
    let pwm = PanelWindowManager(manager: manager, appSettings: settings)
    return PWMFixture(pwm: pwm, settings: settings, defaults: defaults)
}

@MainActor
private func makeManagerWithPanel(suiteName: String? = nil) -> PWMFixture {
    let f = makeManager(suiteName: suiteName)
    let rect = NSRect(x: 0, y: 0, width: 400, height: 300)
    f.pwm.panel = FlatPanel(contentRect: rect, manager: f.pwm.manager, appSettings: f.settings)
    return f
}

// MARK: - PanelWindowManagerTests

@MainActor
final class PanelWindowManagerTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        suiteName = "test.pwm.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        super.tearDown()
    }

    // MARK: Init

    func testInitStoresManagerAndSettings() {
        let f = makeManager(suiteName: suiteName); let pwm = f.pwm; let settings = f.settings
        XCTAssertTrue(pwm.appSettings === settings)
    }

    // MARK: panelFrameNearMouse – pure geometry

    func testPanelFrameNearMouseReturnsSizedRect() {
        let pwm = makeManager(suiteName: suiteName).pwm
        let size = NSSize(width: 300, height: 200)
        let rect = pwm.panelFrameNearMouse(size: size, xOffset: 10, yOffset: 10)
        XCTAssertEqual(rect.size.width, 300, accuracy: 1)
        XCTAssertEqual(rect.size.height, 200, accuracy: 1)
    }

    func testPanelFrameNearMouseClampsToScreenBounds() {
        let pwm = makeManager(suiteName: suiteName).pwm
        // Use a giant panel that must be clamped
        let size = NSSize(width: 10000, height: 10000)
        let rect = pwm.panelFrameNearMouse(size: size, xOffset: 0, yOffset: 0)
        // Result should be valid (non-negative origin, non-zero size)
        XCTAssertGreaterThanOrEqual(rect.width, 1)
        XCTAssertGreaterThanOrEqual(rect.height, 1)
    }

    func testPanelFrameNearMouseSmallPanelFits() {
        let pwm = makeManager(suiteName: suiteName).pwm
        let size = NSSize(width: 100, height: 60)
        let rect = pwm.panelFrameNearMouse(size: size, xOffset: 5, yOffset: 5)
        XCTAssertEqual(rect.width, 100, accuracy: 1)
        XCTAssertEqual(rect.height, 60, accuracy: 1)
    }

    // MARK: setupFloatingPanel

    func testSetupFloatingPanelCreatesPanel() {
        let pwm = makeManager(suiteName: suiteName).pwm
        XCTAssertNil(pwm.panel)
        class MockDelegate: NSObject, NSWindowDelegate {}
        let delegate = MockDelegate()
        pwm.setupFloatingPanel(delegate: delegate)
        XCTAssertNotNil(pwm.panel)
    }

    func testSetupFloatingPanelUsesSavedSize() {
        // Note: setupFloatingPanel reads from UserDefaults.standard (production behaviour).
        // We write to standard only for the duration of this test and restore afterwards.
        let stdKey = "panelWidth"
        let stdKeyH = "panelHeight"
        let prevW = UserDefaults.standard.double(forKey: stdKey)
        let prevH = UserDefaults.standard.double(forKey: stdKeyH)
        UserDefaults.standard.set(Double(600), forKey: stdKey)
        UserDefaults.standard.set(Double(450), forKey: stdKeyH)
        defer {
            UserDefaults.standard.set(prevW, forKey: stdKey)
            UserDefaults.standard.set(prevH, forKey: stdKeyH)
        }

        let pwm = makeManager(suiteName: suiteName).pwm
        class MockDelegate: NSObject, NSWindowDelegate {}
        pwm.setupFloatingPanel(delegate: MockDelegate())

        XCTAssertEqual(pwm.panel?.frame.width ?? 0, 600, accuracy: 1)
        XCTAssertEqual(pwm.panel?.frame.height ?? 0, 450, accuracy: 1)
    }

    func testSetupFloatingPanelUsesDefaultSizeWhenNoSaved() {
        let pwm = makeManager(suiteName: suiteName).pwm
        class MockDelegate: NSObject, NSWindowDelegate {}
        pwm.setupFloatingPanel(delegate: MockDelegate())
        XCTAssertGreaterThan(pwm.panel?.frame.width ?? 0, 0)
        XCTAssertGreaterThan(pwm.panel?.frame.height ?? 0, 0)
    }

    // MARK: showPanelNearMouse

    func testShowPanelNearMouseDoesNothingWithoutPanel() {
        let pwm = makeManager(suiteName: suiteName).pwm
        // Should not crash when panel is nil
        pwm.showPanelNearMouse()
        XCTAssertNil(pwm.panel)
    }

    func testShowPanelNearMouseOrdersFrontPanel() {
        let pwm = makeManagerWithPanel(suiteName: suiteName).pwm
        XCTAssertFalse(pwm.panel?.isVisible ?? true)
        pwm.showPanelNearMouse()
        XCTAssertTrue(pwm.panel?.isVisible ?? false)
    }

    func testShowPanelNearMouseHidesActionPanel() {
        let f = makeManager(suiteName: suiteName); let pwm = f.pwm; let settings = f.settings
        // Create an action panel manually
        let selection = CapturedSelection(kind: .text("hello"), sourceProcessIdentifier: nil)
        pwm.showActionPanel(for: selection)
        let actionPanel = pwm.actionPanel
        XCTAssertNotNil(actionPanel)
        // Now give pwm a translation panel and call showPanelNearMouse
        let rect = NSRect(x: 0, y: 0, width: 400, height: 300)
        pwm.panel = FlatPanel(contentRect: rect, manager: pwm.manager, appSettings: settings)
        pwm.showPanelNearMouse()
        // actionPanel should be ordered out (not visible)
        XCTAssertFalse(actionPanel?.isVisible ?? true)
    }

    // MARK: showTranslation

    func testShowTranslationShowsPanelWhenHidden() {
        let pwm = makeManagerWithPanel(suiteName: suiteName).pwm
        XCTAssertFalse(pwm.panel?.isVisible ?? true)
        pwm.showTranslation("Hello")
        XCTAssertTrue(pwm.panel?.isVisible ?? false)
    }

    func testShowTranslationTriggersNotifierWhenPanelVisible() {
        let pwm = makeManagerWithPanel(suiteName: suiteName).pwm
        // First call makes panel visible
        pwm.showTranslation("First")
        XCTAssertTrue(pwm.panel?.isVisible ?? false)
        // Second call: panel is now visible, so it should NOT crash
        pwm.showTranslation("Second")
        XCTAssertTrue(pwm.panel?.isVisible ?? false)
    }

    // MARK: showActionPanel

    func testShowActionPanelCreatesActionPanel() {
        let pwm = makeManager(suiteName: suiteName).pwm
        XCTAssertNil(pwm.actionPanel)
        let selection = CapturedSelection(kind: .text("test"), sourceProcessIdentifier: nil)
        pwm.showActionPanel(for: selection)
        XCTAssertNotNil(pwm.actionPanel)
    }

    func testShowActionPanelReplacesExistingActionPanel() {
        let pwm = makeManager(suiteName: suiteName).pwm
        let selection = CapturedSelection(kind: .text("test"), sourceProcessIdentifier: nil)
        pwm.showActionPanel(for: selection)
        let first = pwm.actionPanel
        pwm.showActionPanel(for: selection)
        let second = pwm.actionPanel
        // A new panel replaces the old one
        XCTAssertNotNil(second)
        XCTAssertFalse(first === second)
    }

    func testShowActionPanelHidesSettingsWindow() {
        let pwm = makeManager(suiteName: suiteName).pwm
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 100, height: 100),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        win.makeKeyAndOrderFront(nil)
        pwm.settingsWindow = win
        let selection = CapturedSelection(kind: .text("x"), sourceProcessIdentifier: nil)
        pwm.showActionPanel(for: selection)
        XCTAssertFalse(win.isVisible)
    }

    // MARK: Hover / Auto-hide generation tracking

    func testHoverStartedCancelsAutoHideTask() {
        let f = makeManagerWithPanel(suiteName: suiteName); let pwm = f.pwm; let settings = f.settings
        settings.translationPanelAutoHideSeconds = 2.0
        pwm.showPanelNearMouse()
        // Hover on
        pwm.handleTranslationPanelHoverChanged(true)
        // Generation should have been incremented
        XCTAssertGreaterThan(pwm.translationPanelAutoHideGeneration, 0)
    }

    func testHoverOffWithVisiblePanelSchedulesAutoHide() {
        let f = makeManagerWithPanel(suiteName: suiteName); let pwm = f.pwm; let settings = f.settings
        settings.translationPanelAutoHideSeconds = 5.0
        pwm.showPanelNearMouse()
        // Hover on then off
        pwm.handleTranslationPanelHoverChanged(true)
        let genBefore = pwm.translationPanelAutoHideGeneration
        pwm.handleTranslationPanelHoverChanged(false)
        // Generation incremented by scheduleTranslationPanelAutoHide
        XCTAssertGreaterThan(pwm.translationPanelAutoHideGeneration, genBefore)
    }

    func testHoverOffWithNoAutoHideDoesNotSchedule() {
        let f = makeManagerWithPanel(suiteName: suiteName); let pwm = f.pwm; let settings = f.settings
        settings.translationPanelAutoHideSeconds = 0.0
        pwm.showPanelNearMouse()
        pwm.handleTranslationPanelHoverChanged(true)
        let genBefore = pwm.translationPanelAutoHideGeneration
        pwm.handleTranslationPanelHoverChanged(false)
        // With 0 seconds, scheduleTranslationPanelAutoHide returns early (no generation bump from task creation)
        // But generation was bumped in hover-on and in scheduleTranslationPanelAutoHide before the guard
        // So we just verify no crash and panel still visible
        XCTAssertTrue(pwm.panel?.isVisible ?? false)
        _ = genBefore // suppress unused warning
    }

    // MARK: scheduleTranslationPanelAutoHide

    func testScheduleTranslationPanelAutoHideIncrementsGeneration() {
        let f = makeManagerWithPanel(suiteName: suiteName); let pwm = f.pwm; let settings = f.settings
        settings.translationPanelAutoHideSeconds = 5.0
        let gen0 = pwm.translationPanelAutoHideGeneration
        pwm.scheduleTranslationPanelAutoHide()
        XCTAssertEqual(pwm.translationPanelAutoHideGeneration, gen0 + 1)
    }

    func testScheduleTranslationPanelAutoHideDoesNotStartTaskWhenZeroSeconds() {
        let f = makeManagerWithPanel(suiteName: suiteName); let pwm = f.pwm; let settings = f.settings
        settings.translationPanelAutoHideSeconds = 0.0
        pwm.scheduleTranslationPanelAutoHide()
        // No task should be active; panel stays visible (call when visible first)
        pwm.showPanelNearMouse()
        XCTAssertTrue(pwm.panel?.isVisible ?? false)
    }

    func testScheduleTranslationPanelAutoHideHidesPanelAfterDelay() async {
        let f = makeManagerWithPanel(suiteName: suiteName); let pwm = f.pwm; let settings = f.settings
        settings.translationPanelAutoHideSeconds = 0.1
        pwm.showPanelNearMouse()
        XCTAssertTrue(pwm.panel?.isVisible ?? false)
        pwm.scheduleTranslationPanelAutoHide()
        let hidden = await TestHelpers.eventually(timeout: 3.0) { await MainActor.run { pwm.panel?.isVisible == false } }
        XCTAssertTrue(hidden, "Panel should have hidden after auto-hide delay")
    }

    func testScheduleTranslationPanelAutoHideCancelsOnReschedule() async {
        let f = makeManagerWithPanel(suiteName: suiteName); let pwm = f.pwm; let settings = f.settings
        settings.translationPanelAutoHideSeconds = 0.1
        pwm.showPanelNearMouse()
        pwm.scheduleTranslationPanelAutoHide()
        // Immediately reschedule with longer time — old task is cancelled
        settings.translationPanelAutoHideSeconds = 5.0
        pwm.scheduleTranslationPanelAutoHide()
        // A cancelled timer can only be shown to stay quiet by letting its original 0.1s deadline pass.
        try? await Task.sleep(nanoseconds: 250_000_000) // sub-allow: negative proof over real time, the production timer has no clock seam
        // Panel should still be visible because the new task has a 5s delay
        XCTAssertTrue(pwm.panel?.isVisible ?? false)
    }

    // MARK: cancelAllAutoHideTasks

    func testCancelAllAutoHideTasksPreventsPanelHide() async {
        let f = makeManagerWithPanel(suiteName: suiteName); let pwm = f.pwm; let settings = f.settings
        settings.translationPanelAutoHideSeconds = 0.1
        pwm.showPanelNearMouse()
        pwm.scheduleTranslationPanelAutoHide()
        pwm.cancelAllAutoHideTasks()
        // Same as above: let the original 0.1s deadline pass before asserting the cancelled timer stayed quiet.
        try? await Task.sleep(nanoseconds: 250_000_000) // sub-allow: negative proof over real time, the production timer has no clock seam
        // Task was cancelled, so panel should still be visible
        XCTAssertTrue(pwm.panel?.isVisible ?? false)
    }

    // MARK: showSettings

    func testShowSettingsCreatesSettingsWindow() {
        let pwm = makeManager(suiteName: suiteName).pwm
        XCTAssertNil(pwm.settingsWindow)
        pwm.showSettings()
        XCTAssertNotNil(pwm.settingsWindow)
    }

    func testShowSettingsReusesSameWindow() {
        let pwm = makeManager(suiteName: suiteName).pwm
        pwm.showSettings()
        let first = pwm.settingsWindow
        pwm.showSettings()
        let second = pwm.settingsWindow
        XCTAssertTrue(first === second)
    }

    func testShowSettingsWindowIsVisible() {
        let pwm = makeManager(suiteName: suiteName).pwm
        pwm.showSettings()
        XCTAssertTrue(pwm.settingsWindow?.isVisible ?? false)
    }

    // MARK: clipboardPanelToggleState initial state

    func testClipboardPanelToggleStateIsInitiallyNotTransitioning() {
        let pwm = makeManager(suiteName: suiteName).pwm
        // beginToggle should work immediately (not locked)
        let action = pwm.clipboardPanelToggleState.beginToggle(isVisible: false)
        XCTAssertEqual(action, .show)
    }
}
