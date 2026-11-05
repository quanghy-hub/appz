import AppKit
import AppzHotKey
@testable import TranslatZ
import XCTest

final class MockLaunchAtLoginController: LaunchAtLoginControlling, @unchecked Sendable {
    var isEnabled: Bool
    var setEnabledCalledWith: Bool?
    var shouldThrow: Error?

    init(isEnabled: Bool = false) {
        self.isEnabled = isEnabled
    }

    func setEnabled(_ enabled: Bool) throws {
        setEnabledCalledWith = enabled
        if let error = shouldThrow {
            throw error
        }
        isEnabled = enabled
    }
}

@MainActor
final class AppSettingsTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!
    private var backend: InMemorySecretBackend!
    private var credentialStore: TranslationCredentialStore!
    private var mockLaunch: MockLaunchAtLoginController!

    override func setUp() {
        super.setUp()
        suiteName = "test.appsettings.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!
        backend = InMemorySecretBackend()
        credentialStore = TranslationCredentialStore(service: "test.appsettings.\(UUID().uuidString)", backend: backend)
        mockLaunch = MockLaunchAtLoginController(isEnabled: false)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        backend = nil
        credentialStore = nil
        mockLaunch = nil
        super.tearDown()
    }

    func testAppSettingsDefaults() {
        let settings = AppSettings(defaults: defaults, credentialStore: credentialStore, launchAtLogin: mockLaunch)

        XCTAssertFalse(settings.launchAtLogin)
        XCTAssertNil(settings.launchAtLoginError)
        XCTAssertTrue(settings.enableClipboardHistory)
        XCTAssertTrue(settings.ignoreConcealedClipboardItems)
        XCTAssertEqual(settings.clipboardHistoryLimit, 100.0)
        XCTAssertEqual(settings.clipzShortcutText, "option+c")
        XCTAssertEqual(settings.clipzCaptureShortcutText, "option+shift+c")
        XCTAssertEqual(settings.clipzWindowCaptureShortcutText, "option+shift+w")
        XCTAssertEqual(settings.clipzOCRShortcutText, "option+shift+o")
        XCTAssertEqual(settings.uiDebugCaptureShortcutText, "option+shift+u")
        XCTAssertEqual(settings.uiDebugWindowCaptureShortcutText, "option+shift+i")
        XCTAssertEqual(settings.clipzFontSize, 14.0)
        XCTAssertTrue(settings.enableSelectionTranslateHotkey)
        XCTAssertEqual(settings.selectionTranslateShortcutText, "option+d")
        XCTAssertEqual(settings.searchSelectionShortcutText, "option+g")
        XCTAssertFalse(settings.enableHoverTranslateHotkey)
        XCTAssertEqual(settings.hoverTranslateShortcutText, "option+h")
        XCTAssertEqual(settings.translationPanelAutoHideSeconds, 0.0)
        XCTAssertFalse(settings.showOnlyTranslation)
    }

    func testAppSettingsPersistenceThroughDidSet() {
        let settings = AppSettings(defaults: defaults, credentialStore: credentialStore, launchAtLogin: mockLaunch)

        settings.enableClipboardHistory = false
        settings.ignoreConcealedClipboardItems = false
        settings.clipboardHistoryLimit = 50.0
        settings.clipzShortcutText = "command+1"
        settings.clipzCaptureShortcutText = "command+2"
        settings.clipzWindowCaptureShortcutText = "command+3"
        settings.clipzOCRShortcutText = "command+4"
        settings.uiDebugCaptureShortcutText = "command+5"
        settings.uiDebugWindowCaptureShortcutText = "command+6"
        settings.clipzFontSize = 18.0
        settings.enableSelectionTranslateHotkey = false
        settings.selectionTranslateShortcutText = "command+7"
        settings.searchSelectionShortcutText = "command+8"
        settings.enableHoverTranslateHotkey = true
        settings.hoverTranslateShortcutText = "command+9"
        settings.translationPanelAutoHideSeconds = 5.0
        settings.showOnlyTranslation = true

        let reloaded = AppSettings(defaults: defaults, credentialStore: credentialStore, launchAtLogin: mockLaunch)

        XCTAssertFalse(reloaded.enableClipboardHistory)
        XCTAssertFalse(reloaded.ignoreConcealedClipboardItems)
        XCTAssertEqual(reloaded.clipboardHistoryLimit, 50.0)
        XCTAssertEqual(reloaded.clipzShortcutText, "command+1")
        XCTAssertEqual(reloaded.clipzCaptureShortcutText, "command+2")
        XCTAssertEqual(reloaded.clipzWindowCaptureShortcutText, "command+3")
        XCTAssertEqual(reloaded.clipzOCRShortcutText, "command+4")
        XCTAssertEqual(reloaded.uiDebugCaptureShortcutText, "command+5")
        XCTAssertEqual(reloaded.uiDebugWindowCaptureShortcutText, "command+6")
        XCTAssertEqual(reloaded.clipzFontSize, 18.0)
        XCTAssertFalse(reloaded.enableSelectionTranslateHotkey)
        XCTAssertEqual(reloaded.selectionTranslateShortcutText, "command+7")
        XCTAssertEqual(reloaded.searchSelectionShortcutText, "command+8")
        XCTAssertTrue(reloaded.enableHoverTranslateHotkey)
        XCTAssertEqual(reloaded.hoverTranslateShortcutText, "command+9")
        XCTAssertEqual(reloaded.translationPanelAutoHideSeconds, 5.0)
        XCTAssertTrue(reloaded.showOnlyTranslation)
    }

    func testShortcutParsingProperties() {
        let settings = AppSettings(defaults: defaults, credentialStore: credentialStore, launchAtLogin: mockLaunch)

        XCTAssertNotNil(settings.selectionTranslateShortcut)
        XCTAssertNotNil(settings.searchSelectionShortcut)
        XCTAssertNotNil(settings.hoverTranslateShortcut)
        XCTAssertNotNil(settings.clipzShortcut)
        XCTAssertNotNil(settings.clipzCaptureShortcut)
        XCTAssertNotNil(settings.clipzWindowCaptureShortcut)
        XCTAssertNotNil(settings.clipzOCRShortcut)
        XCTAssertNotNil(settings.uiDebugCaptureShortcut)
        XCTAssertNotNil(settings.uiDebugWindowCaptureShortcut)

        settings.selectionTranslateShortcutText = "invalid-shortcut"
        XCTAssertNil(settings.selectionTranslateShortcut)
    }

    func testSetLaunchAtLoginSuccessAndFailure() {
        let settings = AppSettings(defaults: defaults, credentialStore: credentialStore, launchAtLogin: mockLaunch)

        // Success
        settings.setLaunchAtLogin(true)
        XCTAssertTrue(settings.launchAtLogin)
        XCTAssertNil(settings.launchAtLoginError)
        XCTAssertEqual(mockLaunch.setEnabledCalledWith, true)

        // No-op when setting same value
        mockLaunch.setEnabledCalledWith = nil
        settings.setLaunchAtLogin(true)
        XCTAssertNil(mockLaunch.setEnabledCalledWith)

        // Failure
        struct MockError: LocalizedError {
            var errorDescription: String? {
                "Operation not permitted"
            }
        }
        mockLaunch.shouldThrow = MockError()
        settings.setLaunchAtLogin(false)
        XCTAssertTrue(settings.launchAtLogin) // Reverts to controller.isEnabled
        XCTAssertEqual(settings.launchAtLoginError, "Operation not permitted")
    }

    func testLaunchAtLoginController() throws {
        final class StateBox: @unchecked Sendable {
            var isEnabled = false
        }
        let box = StateBox()
        let controller = LaunchAtLoginController(
            getter: { box.isEnabled },
            setter: { box.isEnabled = $0 }
        )

        XCTAssertFalse(controller.isEnabled)
        try controller.setEnabled(true)
        XCTAssertTrue(controller.isEnabled)
        try controller.setEnabled(false)
        XCTAssertFalse(controller.isEnabled)
    }
}
