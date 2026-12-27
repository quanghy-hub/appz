import AppKit
import AppzHotKey
import XCTest

@MainActor
final class FakeHotKeyRegistrar: AppHotKeyRegistrar {
    struct Registration {
        let id: UInt32
        let shortcut: AppzShortcut
        let action: () -> Void
    }

    var unregisterAllCallCount = 0
    var registrations: [Registration] = []
    var shouldFailRegistration = false
    private var nextID: UInt32 = 1

    func register(shortcut: AppzShortcut, action: @escaping () -> Void) -> UInt32? {
        if shouldFailRegistration {
            return nil
        }
        let id = nextID
        nextID += 1
        registrations.append(Registration(id: id, shortcut: shortcut, action: action))
        return id
    }

    func unregisterAll() {
        unregisterAllCallCount += 1
        registrations.removeAll()
    }
}

@MainActor
final class AppHotKeyCoordinatorTests: XCTestCase {
    private var defaultsSuite: UserDefaults!
    private var appSettings: AppSettings!
    private var recordingSettings: ScreenRecordingSettings!
    private var manager: TranslationManager!

    override func setUp() {
        super.setUp()
        defaultsSuite = UserDefaults(suiteName: "AppHotKeyCoordinatorTests.\(UUID().uuidString)")!
        appSettings = AppSettings(defaults: defaultsSuite)
        recordingSettings = ScreenRecordingSettings(defaults: defaultsSuite)
        manager = TranslationManager()
    }

    override func tearDown() {
        defaultsSuite.removePersistentDomain(forName: defaultsSuite.description)
        defaultsSuite = nil
        appSettings = nil
        recordingSettings = nil
        manager = nil
        super.tearDown()
    }

    private func makeActions(
        onSelection: @escaping () -> Void = {},
        onSearch: @escaping () -> Void = {},
        onHover: @escaping () -> Void = {},
        onShowClipz: @escaping () -> Void = {},
        onClipzCapture: @escaping () -> Void = {},
        onClipzWindowCapture: @escaping () -> Void = {},
        onClipzOCR: @escaping () -> Void = {},
        onUIDebugCapture: @escaping () -> Void = {},
        onUIDebugWindowCapture: @escaping () -> Void = {},
        onScreenRecordWindow: @escaping () -> Void = {}
    ) -> AppHotKeyActions {
        AppHotKeyActions(
            selectionTranslate: onSelection,
            searchSelection: onSearch,
            hoverTranslate: onHover,
            showClipz: onShowClipz,
            clipzCapture: onClipzCapture,
            clipzWindowCapture: onClipzWindowCapture,
            clipzOCR: onClipzOCR,
            uiDebugCapture: onUIDebugCapture,
            uiDebugWindowCapture: onUIDebugWindowCapture,
            screenRecordWindow: onScreenRecordWindow
        )
    }

    func testRegisterAllWithDefaultRegistrar() {
        let coordinator = AppHotKeyCoordinator()
        XCTAssertTrue(coordinator.registrar === AppzGlobalHotKeyManager.shared)
    }

    func testRegisterAllUnregistersAllAndRegistersShortcuts() {
        let fake = FakeHotKeyRegistrar()
        let coordinator = AppHotKeyCoordinator(registrar: fake)

        appSettings.enableSelectionTranslateHotkey = true
        appSettings.enableHoverTranslateHotkey = true
        appSettings.enableClipboardHistory = true

        coordinator.registerAll(
            appSettings: appSettings,
            screenRecordingSettings: recordingSettings,
            actions: makeActions()
        )

        XCTAssertEqual(fake.unregisterAllCallCount, 1)
        XCTAssertFalse(fake.registrations.isEmpty)
    }

    func testRegisterAllSkipsRegistrationWhenPlanUnchangedUnlessForce() {
        let fake = FakeHotKeyRegistrar()
        let coordinator = AppHotKeyCoordinator(registrar: fake)

        coordinator.registerAll(
            appSettings: appSettings,
            screenRecordingSettings: recordingSettings,
            actions: makeActions()
        )
        XCTAssertEqual(fake.unregisterAllCallCount, 1)
        let initialCount = fake.registrations.count

        coordinator.registerAll(
            appSettings: appSettings,
            screenRecordingSettings: recordingSettings,
            actions: makeActions(),
            force: false
        )
        XCTAssertEqual(fake.unregisterAllCallCount, 1)
        XCTAssertEqual(fake.registrations.count, initialCount)

        coordinator.registerAll(
            appSettings: appSettings,
            screenRecordingSettings: recordingSettings,
            actions: makeActions(),
            force: true
        )
        XCTAssertEqual(fake.unregisterAllCallCount, 2)
        XCTAssertEqual(fake.registrations.count, initialCount)
    }

    func testRegisterAllShortcutParseFailures() {
        let fake = FakeHotKeyRegistrar()
        let coordinator = AppHotKeyCoordinator(registrar: fake)

        appSettings.selectionTranslateShortcutText = "NotAValidShortcut!@#$"
        XCTAssertNil(appSettings.selectionTranslateShortcut)

        coordinator.registerAll(
            appSettings: appSettings,
            screenRecordingSettings: recordingSettings,
            actions: makeActions()
        )

        XCTAssertFalse(fake.registrations.contains { $0.shortcut == appSettings.selectionTranslateShortcut })
    }

    func testRegisterAllDisabledHotkeysAreSkipped() {
        let fake = FakeHotKeyRegistrar()
        let coordinator = AppHotKeyCoordinator(registrar: fake)

        appSettings.enableSelectionTranslateHotkey = false
        appSettings.enableHoverTranslateHotkey = false
        appSettings.enableClipboardHistory = false

        coordinator.registerAll(
            appSettings: appSettings,
            screenRecordingSettings: recordingSettings,
            actions: makeActions()
        )

        // Only searchSelection and screenRecordWindow are enabled
        XCTAssertEqual(fake.registrations.count, 2)
    }

    func testRegisterAllWhenRegistrarReturnsNilHandlesFailureGracefully() {
        let fake = FakeHotKeyRegistrar()
        fake.shouldFailRegistration = true
        let coordinator = AppHotKeyCoordinator(registrar: fake)

        coordinator.registerAll(
            appSettings: appSettings,
            screenRecordingSettings: recordingSettings,
            actions: makeActions()
        )

        XCTAssertEqual(fake.unregisterAllCallCount, 1)
        XCTAssertTrue(fake.registrations.isEmpty)
    }

    func testRegisteredActionsAreTriggeredWhenInvoked() {
        let fake = FakeHotKeyRegistrar()
        let coordinator = AppHotKeyCoordinator(registrar: fake)

        appSettings.enableSelectionTranslateHotkey = true
        appSettings.enableHoverTranslateHotkey = true
        appSettings.enableClipboardHistory = true

        var triggered: [String: Bool] = [:]
        let actions = makeActions(
            onSelection: { triggered["selection"] = true },
            onSearch: { triggered["search"] = true },
            onHover: { triggered["hover"] = true },
            onShowClipz: { triggered["showClipz"] = true },
            onClipzCapture: { triggered["clipzCapture"] = true },
            onClipzWindowCapture: { triggered["clipzWindowCapture"] = true },
            onClipzOCR: { triggered["clipzOCR"] = true },
            onUIDebugCapture: { triggered["uiDebugCapture"] = true },
            onUIDebugWindowCapture: { triggered["uiDebugWindowCapture"] = true },
            onScreenRecordWindow: { triggered["screenRecord"] = true }
        )

        coordinator.registerAll(
            appSettings: appSettings,
            screenRecordingSettings: recordingSettings,
            actions: actions
        )

        for reg in fake.registrations {
            reg.action()
        }

        XCTAssertEqual(triggered["selection"], true)
        XCTAssertEqual(triggered["search"], true)
        XCTAssertEqual(triggered["hover"], true)
        XCTAssertEqual(triggered["showClipz"], true)
        XCTAssertEqual(triggered["clipzCapture"], true)
        XCTAssertEqual(triggered["clipzWindowCapture"], true)
        XCTAssertEqual(triggered["clipzOCR"], true)
        XCTAssertEqual(triggered["uiDebugCapture"], true)
        XCTAssertEqual(triggered["uiDebugWindowCapture"], true)
        XCTAssertEqual(triggered["screenRecord"], true)
    }

    func testRegisterAllSkipsDuplicateShortcutSoEarlierWins() {
        let fake = FakeHotKeyRegistrar()
        let coordinator = AppHotKeyCoordinator(registrar: fake)

        appSettings.enableSelectionTranslateHotkey = true
        appSettings.enableHoverTranslateHotkey = true
        appSettings.enableClipboardHistory = false
        appSettings.hoverTranslateShortcutText = appSettings.selectionTranslateShortcutText

        var triggered: [String] = []
        let actions = makeActions(
            onSelection: { triggered.append("selection") },
            onHover: { triggered.append("hover") }
        )

        coordinator.registerAll(
            appSettings: appSettings,
            screenRecordingSettings: recordingSettings,
            actions: actions
        )

        // search, selection (wins), screenRecord; hover is skipped as duplicate
        XCTAssertEqual(fake.registrations.count, 3)
        for reg in fake.registrations {
            reg.action()
        }
        XCTAssertEqual(triggered, ["selection"])
    }
}
