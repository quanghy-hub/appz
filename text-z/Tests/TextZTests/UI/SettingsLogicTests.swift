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
    }

    // MARK: - Font Size

    func testFontSizeValidationAndClamping() {
        XCTAssertEqual(SettingsLogic.clampFontSize(5), 11)
        XCTAssertEqual(SettingsLogic.clampFontSize(11), 11)
        XCTAssertEqual(SettingsLogic.clampFontSize(14), 14)
        XCTAssertEqual(SettingsLogic.clampFontSize(20), 20)
        XCTAssertEqual(SettingsLogic.clampFontSize(50), 20)
    }

    // MARK: - Auto-Hide Seconds

    func testAutoHideSecondsValidationAndClamping() {
        XCTAssertEqual(SettingsLogic.clampAutoHideSeconds(-5), 0)
        XCTAssertEqual(SettingsLogic.clampAutoHideSeconds(0), 0)
        XCTAssertEqual(SettingsLogic.clampAutoHideSeconds(15), 15)
        XCTAssertEqual(SettingsLogic.clampAutoHideSeconds(30), 30)
        XCTAssertEqual(SettingsLogic.clampAutoHideSeconds(45), 30)
    }

    func testClampsHandleNaN() {
        // NaN từ slider/`Double` hỏng phải rơi về mốc dưới, không trap ở `Int(...)`.
        XCTAssertEqual(SettingsLogic.clampHistoryLimit(.nan), 10)
        XCTAssertEqual(SettingsLogic.clampFontSize(.nan), 11)
        XCTAssertEqual(SettingsLogic.clampAutoHideSeconds(.nan), 0)
        XCTAssertEqual(SettingsLogic.formatAutoHideSeconds(.nan), "Off")
    }

    func testAutoHideSecondsParsingAndFormatting() {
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
}
