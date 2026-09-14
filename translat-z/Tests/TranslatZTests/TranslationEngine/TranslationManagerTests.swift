import AppKit
@testable import TranslatZ
import XCTest

final class TranslationManagerTests: XCTestCase {
    @MainActor
    func testTranslationManager() {
        let manager = TranslationManager()
        XCTAssertTrue(manager.availableEngines.contains("Google Translate"))
        XCTAssertTrue(manager.availableEngines.contains("Youdao Translate"))
        let settings = AppSettings()
        XCTAssertEqual(settings.clipzWindowCaptureShortcutText, "option+shift+w")
        XCTAssertEqual(settings.clipzOCRShortcutText, "option+shift+o")
        XCTAssertEqual(settings.uiDebugCaptureShortcutText, "option+shift+u")
        XCTAssertEqual(settings.uiDebugWindowCaptureShortcutText, "option+shift+i")
    }
}
