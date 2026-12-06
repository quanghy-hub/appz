import AppKit
import AppzTranslation
import XCTest

@MainActor
final class SettingsLogicTests: XCTestCase {
    private var testDefaults: UserDefaults!
    private var suiteName: String!

    override func setUp() async throws {
        try await super.setUp()
        suiteName = "SettingsLogicTests-\(UUID().uuidString)"
        testDefaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() async throws {
        if let suiteName {
            testDefaults?.removePersistentDomain(forName: suiteName)
        }
        testDefaults = nil
        try await super.tearDown()
    }

    // MARK: - Clipboard History Limit

    func testClipboardHistoryLimitValidationAndClamping() {
        XCTAssertEqual(SettingsLogic.clampHistoryLimit(5), 10)
        XCTAssertEqual(SettingsLogic.clampHistoryLimit(10), 10)
        XCTAssertEqual(SettingsLogic.clampHistoryLimit(100), 100)
        XCTAssertEqual(SettingsLogic.clampHistoryLimit(500), 500)
        XCTAssertEqual(SettingsLogic.clampHistoryLimit(999), 500)

        XCTAssertFalse(SettingsLogic.isValidHistoryLimit(9))
        XCTAssertTrue(SettingsLogic.isValidHistoryLimit(10))
        XCTAssertTrue(SettingsLogic.isValidHistoryLimit(250))
        XCTAssertTrue(SettingsLogic.isValidHistoryLimit(500))
        XCTAssertFalse(SettingsLogic.isValidHistoryLimit(501))
    }

    func testClipboardHistoryLimitParsingAndFormatting() {
        XCTAssertEqual(SettingsLogic.parseHistoryLimit("50 items"), 50)
        XCTAssertEqual(SettingsLogic.parseHistoryLimit("250"), 250)
        XCTAssertEqual(SettingsLogic.parseHistoryLimit("  300 items  "), 300)
        XCTAssertEqual(SettingsLogic.parseHistoryLimit("5"), 10) // clamped
        XCTAssertEqual(SettingsLogic.parseHistoryLimit("1000 items"), 500) // clamped
        XCTAssertNil(SettingsLogic.parseHistoryLimit("abc"))
        XCTAssertNil(SettingsLogic.parseHistoryLimit(""))
        XCTAssertNil(SettingsLogic.parseHistoryLimit("   "))
        XCTAssertNil(SettingsLogic.parseHistoryLimit("NaN"))
        XCTAssertNil(SettingsLogic.parseHistoryLimit("Infinity"))

        XCTAssertEqual(SettingsLogic.formatHistoryLimit(100), "100 items")
        XCTAssertEqual(SettingsLogic.formatHistoryLimit(5), "10 items")
        XCTAssertEqual(SettingsLogic.formatHistoryLimit(600), "500 items")
    }

    // MARK: - Font Size

    func testFontSizeValidationAndClamping() {
        XCTAssertEqual(SettingsLogic.clampFontSize(5), 11)
        XCTAssertEqual(SettingsLogic.clampFontSize(11), 11)
        XCTAssertEqual(SettingsLogic.clampFontSize(14), 14)
        XCTAssertEqual(SettingsLogic.clampFontSize(20), 20)
        XCTAssertEqual(SettingsLogic.clampFontSize(50), 20)

        XCTAssertFalse(SettingsLogic.isValidFontSize(10))
        XCTAssertTrue(SettingsLogic.isValidFontSize(11))
        XCTAssertTrue(SettingsLogic.isValidFontSize(15))
        XCTAssertTrue(SettingsLogic.isValidFontSize(20))
        XCTAssertFalse(SettingsLogic.isValidFontSize(21))
    }

    func testFontSizeParsingAndFormatting() {
        XCTAssertEqual(SettingsLogic.parseFontSize("14 pt"), 14)
        XCTAssertEqual(SettingsLogic.parseFontSize("12"), 12)
        XCTAssertEqual(SettingsLogic.parseFontSize("  18 pt  "), 18)
        XCTAssertEqual(SettingsLogic.parseFontSize("5 pt"), 11) // clamped
        XCTAssertEqual(SettingsLogic.parseFontSize("30 pt"), 20) // clamped
        XCTAssertNil(SettingsLogic.parseFontSize("invalid"))
        XCTAssertNil(SettingsLogic.parseFontSize(""))
        XCTAssertNil(SettingsLogic.parseFontSize("   "))
        XCTAssertNil(SettingsLogic.parseFontSize("NaN"))
        XCTAssertNil(SettingsLogic.parseFontSize("Infinity"))

        XCTAssertEqual(SettingsLogic.formatFontSize(14), "14 pt")
        XCTAssertEqual(SettingsLogic.formatFontSize(9), "11 pt")
        XCTAssertEqual(SettingsLogic.formatFontSize(25), "20 pt")
    }

    // MARK: - Auto-Hide Seconds

    func testAutoHideSecondsValidationAndClamping() {
        XCTAssertEqual(SettingsLogic.clampAutoHideSeconds(-5), 0)
        XCTAssertEqual(SettingsLogic.clampAutoHideSeconds(0), 0)
        XCTAssertEqual(SettingsLogic.clampAutoHideSeconds(15), 15)
        XCTAssertEqual(SettingsLogic.clampAutoHideSeconds(30), 30)
        XCTAssertEqual(SettingsLogic.clampAutoHideSeconds(45), 30)

        XCTAssertFalse(SettingsLogic.isValidAutoHideSeconds(-1))
        XCTAssertTrue(SettingsLogic.isValidAutoHideSeconds(0))
        XCTAssertTrue(SettingsLogic.isValidAutoHideSeconds(15))
        XCTAssertTrue(SettingsLogic.isValidAutoHideSeconds(30))
        XCTAssertFalse(SettingsLogic.isValidAutoHideSeconds(31))
    }

    func testAutoHideSecondsParsingAndFormatting() {
        XCTAssertEqual(SettingsLogic.parseAutoHideSeconds("Off"), 0)
        XCTAssertEqual(SettingsLogic.parseAutoHideSeconds("off"), 0)
        XCTAssertEqual(SettingsLogic.parseAutoHideSeconds("0"), 0)
        XCTAssertEqual(SettingsLogic.parseAutoHideSeconds("5s"), 5)
        XCTAssertEqual(SettingsLogic.parseAutoHideSeconds("  10 s  "), 10)
        XCTAssertEqual(SettingsLogic.parseAutoHideSeconds("-5s"), 0) // clamped
        XCTAssertEqual(SettingsLogic.parseAutoHideSeconds("60s"), 30) // clamped
        XCTAssertNil(SettingsLogic.parseAutoHideSeconds("invalid"))
        XCTAssertNil(SettingsLogic.parseAutoHideSeconds(""))
        XCTAssertNil(SettingsLogic.parseAutoHideSeconds("   "))
        XCTAssertNil(SettingsLogic.parseAutoHideSeconds("NaN"))
        XCTAssertNil(SettingsLogic.parseAutoHideSeconds("Infinity"))

        XCTAssertEqual(SettingsLogic.formatAutoHideSeconds(0), "Off")
        XCTAssertEqual(SettingsLogic.formatAutoHideSeconds(5), "5s")
        XCTAssertEqual(SettingsLogic.formatAutoHideSeconds(2.5, step: 0.5), "2.5s")
        XCTAssertEqual(SettingsLogic.formatAutoHideSeconds(-1), "Off")
        XCTAssertEqual(SettingsLogic.formatAutoHideSeconds(40), "30s")
    }

    // MARK: - Display Folder Name

    func testDisplayFolderName() {
        XCTAssertEqual(SettingsLogic.displayFolderName(for: ""), "Downloads")
        XCTAssertEqual(SettingsLogic.displayFolderName(for: "   "), "Downloads")
        XCTAssertEqual(SettingsLogic.displayFolderName(for: "/Users/test/Documents"), "Documents")
        XCTAssertEqual(SettingsLogic.displayFolderName(for: "/Users/test/Documents/"), "Documents")
        XCTAssertEqual(SettingsLogic.displayFolderName(for: "/"), "/")
    }

    // MARK: - Screen Recording Settings Section Closures

    func testScreenRecordingSectionDefaultDirectoryClosureUpdatesSettings() {
        let settings = ScreenRecordingSettings(defaults: testDefaults)
        let section = ScreenRecordingSettingsSection(settings: settings)
        let targetURL = URL(fileURLWithPath: "/tmp/custom-captures")

        section.onDirectoryChosen(targetURL)
        XCTAssertEqual(settings.outputDirectoryPath, "/tmp/custom-captures")
    }

    func testScreenRecordingSectionCustomDirectoryClosureIsInvoked() {
        let settings = ScreenRecordingSettings(defaults: testDefaults)
        var invokedURL: URL?
        let section = ScreenRecordingSettingsSection(settings: settings) { url in
            invokedURL = url
        }
        let targetURL = URL(fileURLWithPath: "/tmp/custom-captures-2")

        section.chooseOutputDirectory(runner: { _ in
            (.OK, targetURL)
        })

        XCTAssertEqual(invokedURL, targetURL)
    }

    func testScreenRecordingSectionCancelledRunnerDoesNotInvokeClosure() {
        let settings = ScreenRecordingSettings(defaults: testDefaults)
        var invoked = false
        let section = ScreenRecordingSettingsSection(settings: settings) { _ in
            invoked = true
        }

        section.chooseOutputDirectory(runner: { _ in
            (.cancel, nil)
        })

        XCTAssertFalse(invoked)
    }

    // MARK: - Settings Views Dependency Injection and Offline Toggle

    func testSettingsViewsInjectionAndOfflineToggle() {
        let credBackend = InMemorySecretBackend()
        let credentialStore = TranslationCredentialStore(service: suiteName, backend: credBackend)
        let launchCtl = MockLaunchAtLoginController()
        let appSettings = AppSettings(defaults: testDefaults, credentialStore: credentialStore, launchAtLogin: launchCtl)
        let manager = TranslationManager(defaults: testDefaults, credentialStore: credentialStore, engines: [])
        let screenSettings = ScreenRecordingSettings(defaults: testDefaults)

        // Verify SettingsView accepts injected dependencies
        let settingsView = SettingsView(
            manager: manager,
            appSettings: appSettings,
            screenRecordingSettings: screenSettings
        )
        XCTAssertNotNil(settingsView.body)

        // Verify ClipZSettingsTab accepts injected dependencies
        let clipzTab = ClipZSettingsTab(
            appSettings: appSettings,
            screenRecordingSettings: screenSettings
        )
        XCTAssertNotNil(clipzTab.body)

        // Verify TranslatZSettingsTab accepts manager and appSettings
        let translatzTab = TranslatZSettingsTab(
            manager: manager,
            appSettings: appSettings
        )
        XCTAssertNotNil(translatzTab.body)

        // Verify offlineTranslationEnabled default and mutation
        XCTAssertFalse(manager.offlineTranslationEnabled)
        manager.offlineTranslationEnabled = true
        XCTAssertTrue(manager.offlineTranslationEnabled)
        XCTAssertEqual(testDefaults.bool(forKey: "offlineTranslationEnabled"), true)
    }
}
