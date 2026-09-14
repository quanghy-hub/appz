@testable import MacMouseCore
import XCTest

final class GeneralSettingsTests: XCTestCase {
    func testDefaultGeneralSettings() {
        let settings = GeneralSettings.default
        XCTAssertFalse(settings.launchAtLogin)
    }

    func testAppConfigEncodeDecodePreservesGeneralSettings() throws {
        var config = AppConfig.default
        config.general.launchAtLogin = true

        let encoder = JSONEncoder()
        let decoder = JSONDecoder()

        let data = try encoder.encode(config)
        let decoded = try decoder.decode(AppConfig.self, from: data)

        XCTAssertTrue(decoded.general.launchAtLogin)
    }

    func testAppConfigBackwardCompatibilityWithoutGeneralKey() throws {
        let jsonWithoutGeneral = "{}"
        let data = try XCTUnwrap(jsonWithoutGeneral.data(using: .utf8))

        let decoder = JSONDecoder()
        let config = try decoder.decode(AppConfig.self, from: data)

        XCTAssertFalse(config.general.launchAtLogin)
    }
}
