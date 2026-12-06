import Foundation
import XCTest

/// Regression coverage for the `translatz://` deep link registration.
///
/// `AppDelegateRegressionTests` calls the `application(_:open:)` handler directly, which stays green even when the
/// bundle never registers the URL scheme. These tests inspect the actual Info.plist sources instead.
final class AppURLSchemeRegistrationTests: XCTestCase {
    /// `.../translat-z/Tests/TranslatZTests/App/AppURLSchemeRegistrationTests.swift` -> `.../translat-z/`
    private var appRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // App
            .deletingLastPathComponent() // TranslatZTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // translat-z
    }

    func testSourceInfoPlistRegistersTranslatZURLScheme() throws {
        let plistURL = appRoot.appendingPathComponent("Sources/TranslatZ/Info.plist")
        let data = try Data(contentsOf: plistURL)
        let plist = try XCTUnwrap(
            try PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any]
        )

        let urlTypes = try XCTUnwrap(plist["CFBundleURLTypes"] as? [[String: Any]])
        let schemes = urlTypes.flatMap { $0["CFBundleURLSchemes"] as? [String] ?? [] }

        XCTAssertTrue(schemes.contains("translatz"), "Info.plist must register the translatz URL scheme, got \(schemes)")
    }

    func testProjectYAMLRegistersTranslatZURLScheme() throws {
        let projectURL = appRoot.appendingPathComponent("project.yml")
        let project = try String(contentsOf: projectURL, encoding: .utf8)

        XCTAssertTrue(project.contains("CFBundleURLTypes"), "project.yml must declare CFBundleURLTypes so regenerating keeps it")
        XCTAssertTrue(project.contains("- translatz"), "project.yml must list the translatz scheme")
    }
}
