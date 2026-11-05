import Foundation
@testable import TranslatZ
import XCTest

final class ClipboardPrivacySettingTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        suiteName = "ClipboardPrivacySettingTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() {
        if let suiteName {
            defaults?.removePersistentDomain(forName: suiteName)
        }
        defaults = nil
        suiteName = nil
        super.tearDown()
    }

    func testIgnoreConcealedClipboardItemsDefaultAndPersistence() {
        let store = TranslationSettingsStore(defaults: defaults)

        // Assert default is true when key is absent
        let initialSettings = store.load()
        XCTAssertTrue(initialSettings.ignoreConcealedClipboardItems)

        // Save false and assert load() returns false
        store.save(false, for: TranslationSettingsStore.Key.ignoreConcealedClipboardItems)
        let updatedSettings = store.load()
        XCTAssertFalse(updatedSettings.ignoreConcealedClipboardItems)

        // Assert a second store on the same suite sees false
        let secondStore = TranslationSettingsStore(defaults: defaults)
        let secondSettings = secondStore.load()
        XCTAssertFalse(secondSettings.ignoreConcealedClipboardItems)
    }
}
