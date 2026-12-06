import AppKit
import AppzTranslation
import XCTest

final class TranslationManagerTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!
    private var credentialStore: TranslationCredentialStore!

    override func setUp() {
        super.setUp()
        suiteName = "test.translationmanager.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!
        credentialStore = TranslationCredentialStore(service: suiteName, backend: InMemorySecretBackend())
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        credentialStore = nil
        super.tearDown()
    }

    @MainActor
    func testTranslationManager() {
        let manager = TranslationManager(
            defaults: defaults,
            credentialStore: credentialStore
        )
        XCTAssertTrue(manager.availableEngines.contains("Google Translate"))
        XCTAssertTrue(manager.availableEngines.contains("Youdao Translate"))
        let settings = AppSettings(
            defaults: defaults,
            credentialStore: credentialStore,
            launchAtLogin: MockLaunchAtLoginController()
        )
        XCTAssertEqual(settings.clipzWindowCaptureShortcutText, "option+shift+w")
        XCTAssertEqual(settings.clipzOCRShortcutText, "option+shift+o")
        XCTAssertEqual(settings.uiDebugCaptureShortcutText, "option+shift+u")
        XCTAssertEqual(settings.uiDebugWindowCaptureShortcutText, "option+shift+i")
    }
}
