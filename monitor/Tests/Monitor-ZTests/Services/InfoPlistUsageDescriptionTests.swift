import Foundation
import Testing

/// Regression guard for the two TCC prompts Monitor-Z can trigger:
/// - `BrowserAudioController` drives Safari/Chrome with Apple Events → `NSAppleEventsUsageDescription`.
/// - `ProcessGainRenderer` creates Core Audio process taps → `NSAudioCaptureUsageDescription` (macOS 14.2+).
/// Without the keys macOS either terminates the app or silently delivers zeroed audio.
/// The test reads the *source* plist (the tests are unhosted, so the app bundle's Info.plist is not loaded)
/// and the XcodeGen spec that regenerates it, so the two cannot drift apart silently.
@Suite("App Info.plist Usage Descriptions")
struct InfoPlistUsageDescriptionTests {
    private static let appleEventsKey = "NSAppleEventsUsageDescription"
    private static let audioCaptureKey = "NSAudioCaptureUsageDescription"

    /// Directory of the `monitor` app (…/monitor), resolved from this file's path.
    private var monitorRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // Services
            .deletingLastPathComponent() // Monitor-ZTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // monitor
    }

    private var infoPlistURL: URL {
        monitorRoot.appendingPathComponent("Sources/Monitor-Z/Info.plist")
    }

    private var projectYMLURL: URL {
        monitorRoot.appendingPathComponent("project.yml")
    }

    private func infoPlist() throws -> [String: Any] {
        let data = try Data(contentsOf: infoPlistURL)
        let plist = try PropertyListSerialization.propertyList(from: data, format: nil)
        return try #require(plist as? [String: Any], "Info.plist must be a dictionary")
    }

    private func usageDescription(_ key: String) throws -> String {
        let value = try #require(infoPlist()[key] as? String, "\(key) must be present in Info.plist")
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        #expect(!trimmed.isEmpty, "\(key) must be a non-empty user-facing sentence")
        return value
    }

    private func usageDescriptionFromPlist() throws -> String {
        try usageDescription(Self.appleEventsKey)
    }

    @Test("Info.plist declares a non-empty NSAppleEventsUsageDescription")
    func plistDeclaresAppleEventsUsage() throws {
        let description = try usageDescriptionFromPlist()
        // Must read like a sentence, not a token.
        #expect(description.count > 20, "Usage description should explain what the Apple Events are used for")
        #expect(description.contains(" "), "Usage description should be a sentence, got: \(description)")
    }

    @Test("Info.plist declares a non-empty NSAudioCaptureUsageDescription for the Core Audio process taps")
    func plistDeclaresAudioCaptureUsage() throws {
        let description = try usageDescription(Self.audioCaptureKey)
        #expect(description.count > 20, "Usage description should explain what the captured audio is used for")
        #expect(description.contains(" "), "Usage description should be a sentence, got: \(description)")
    }

    @Test("project.yml carries the same NSAppleEventsUsageDescription (XcodeGen regenerates the plist)")
    func projectYMLMatchesPlist() throws {
        let description = try usageDescriptionFromPlist()
        let yml = try String(contentsOf: projectYMLURL, encoding: .utf8)
        #expect(
            yml.contains("\(Self.appleEventsKey):"),
            "project.yml info.properties must declare \(Self.appleEventsKey)"
        )
        #expect(yml.contains(description), "project.yml must keep the exact plist sentence so regeneration matches")
    }

    @Test("project.yml carries the same NSAudioCaptureUsageDescription")
    func projectYMLDeclaresAudioCaptureUsage() throws {
        let description = try usageDescription(Self.audioCaptureKey)
        let yml = try String(contentsOf: projectYMLURL, encoding: .utf8)
        #expect(
            yml.contains("\(Self.audioCaptureKey):"),
            "project.yml info.properties must declare \(Self.audioCaptureKey)"
        )
        #expect(yml.contains(description), "project.yml must keep the exact plist sentence so regeneration matches")
    }

    @Test("Info.plist does not request microphone or screen-capture permissions the app never uses")
    func noUnneededCapturePermissions() throws {
        let plist = try infoPlist()
        #expect(plist["NSMicrophoneUsageDescription"] == nil)
        #expect(plist["NSScreenCaptureUsageDescription"] == nil)
    }
}
