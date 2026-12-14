import Foundation
import XCTest

/// Regression coverage for the `textz://` deep link registration.
///
/// `AppDelegateRegressionTests` calls the `application(_:open:)` handler directly, which stays green even when the
/// bundle never registers the URL scheme. These tests inspect the actual Info.plist sources instead.
final class AppURLSchemeRegistrationTests: XCTestCase {
    /// `.../text-z/Tests/TextZTests/App/AppURLSchemeRegistrationTests.swift` -> `.../text-z/`
    private var appRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // App
            .deletingLastPathComponent() // TextZTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // text-z
    }

    func testSourceInfoPlistRegistersTextZURLScheme() throws {
        let plistURL = appRoot.appendingPathComponent("Sources/TextZ/Info.plist")
        let data = try Data(contentsOf: plistURL)
        let plist = try XCTUnwrap(
            try PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any]
        )

        let urlTypes = try XCTUnwrap(plist["CFBundleURLTypes"] as? [[String: Any]])
        let schemes = urlTypes.flatMap { $0["CFBundleURLSchemes"] as? [String] ?? [] }

        XCTAssertTrue(schemes.contains("textz"), "Info.plist must register the textz URL scheme, got \(schemes)")
    }

    func testProjectYAMLRegistersTextZURLScheme() throws {
        let projectURL = appRoot.appendingPathComponent("project.yml")
        let project = try String(contentsOf: projectURL, encoding: .utf8)

        XCTAssertTrue(project.contains("CFBundleURLTypes"), "project.yml must declare CFBundleURLTypes so regenerating keeps it")
        XCTAssertTrue(project.contains("- textz"), "project.yml must list the textz scheme")
    }
}
