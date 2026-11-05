import Foundation
import Testing

// MARK: - Helpers

/// Creates a minimal fake `.app` bundle at `baseDir/<name>.app` with the given bundle identifier.
/// Returns the URL of the `.app` directory. The caller is responsible for cleanup.
private func makeFakeApp(
    name: String,
    bundleIdentifier: String,
    inside baseDir: URL,
    fileManager: FileManager = .default
) throws -> URL {
    let appURL = baseDir.appendingPathComponent("\(name).app")
    let contentsURL = appURL.appendingPathComponent("Contents")
    try fileManager.createDirectory(at: contentsURL, withIntermediateDirectories: true)
    let plist: [String: String] = ["CFBundleIdentifier": bundleIdentifier]
    let plistData = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
    try plistData.write(to: contentsURL.appendingPathComponent("Info.plist"))
    return appURL
}

@Suite("MusicReplacement Tests")
struct MusicReplacementTests {
    // MARK: - Nil / empty

    @Test("Parse empty string returns nil")
    func parseEmpty() throws {
        let result = try MusicReplacement.parse("")
        #expect(result == nil)
    }

    @Test("Parse whitespace string returns nil")
    func parseWhitespace() throws {
        let result = try MusicReplacement.parse("   \n ")
        #expect(result == nil)
    }

    // MARK: - Website URLs

    @Test("Parse valid HTTPS URL")
    func parseValidHTTPS() throws {
        let result = try MusicReplacement.parse("https://example.com")
        #expect(result?.kind == .website)
        #expect(result?.url.absoluteString == "https://example.com")
    }

    @Test("Parse valid HTTP URL")
    func parseValidHTTP() throws {
        let result = try MusicReplacement.parse("http://example.com")
        #expect(result?.kind == .website)
        #expect(result?.url.absoluteString == "http://example.com")
    }

    @Test("Stored value for website")
    func storedValueWebsite() throws {
        let replacement = try #require(try MusicReplacement.parse("https://apple.com"))
        #expect(replacement.storedValue == "https://apple.com")
    }

    // MARK: - Valid .app bundle (fake, no dependency on /System/Applications)

    @Test("Parse valid App path")
    func parseValidApp() throws {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("MRTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tmp) }

        let appURL = try makeFakeApp(name: "Dummy", bundleIdentifier: "com.test.dummy", inside: tmp)
        let result = try MusicReplacement.parse(appURL.path)
        #expect(result?.kind == .application)
        // resolvingSymlinksInPath may change the path; just check the last component
        #expect(result?.url.lastPathComponent == "Dummy.app")
        #expect(result?.storedValue == result?.url.path)
    }

    @Test("Parse symlinked .app bundle")
    func parseSymlinkedApp() throws {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("MRTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tmp) }

        let realApp = try makeFakeApp(name: "Real", bundleIdentifier: "com.test.real", inside: tmp)
        let linkURL = tmp.appendingPathComponent("Link.app")
        try FileManager.default.createSymbolicLink(at: linkURL, withDestinationURL: realApp)

        // Symlink should be resolved and accepted
        let result = try MusicReplacement.parse(linkURL.path)
        #expect(result?.kind == .application)
    }

    @Test("Stored value for application")
    func storedValueApp() throws {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("MRTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tmp) }

        let appURL = try makeFakeApp(name: "StoreTest", bundleIdentifier: "com.test.store", inside: tmp)
        let replacement = try #require(try MusicReplacement.parse(appURL.path))
        // storedValue must be the resolved absolute path string
        #expect(!replacement.storedValue.isEmpty)
        #expect(replacement.storedValue.hasSuffix(".app"))
    }

    @Test("Equatable check")
    func equatable() throws {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("MRTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tmp) }

        let appURL = try makeFakeApp(name: "EqApp", bundleIdentifier: "com.test.eq", inside: tmp)
        let app1 = try #require(try MusicReplacement.parse(appURL.path))
        let app2 = try #require(try MusicReplacement.parse(appURL.path))
        let web1 = try #require(try MusicReplacement.parse("https://example.com"))

        #expect(app1 == app2)
        #expect(app1 != web1)
    }

    // MARK: - Rejection cases

    @Test("Parse non-existent App throws applicationDoesNotExist")
    func parseNonExistentApp() {
        #expect(throws: MusicReplacement.ValidationError.applicationDoesNotExist) {
            _ = try MusicReplacement.parse("/tmp/\(UUID().uuidString)/DoesNotExist.app")
        }
    }

    @Test("Plain file named .app is rejected (applicationRequired)")
    func parsePlainFileNamedApp() throws {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("MRTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        // Create a regular file (not a directory) with .app extension
        let filePath = tmp.appendingPathComponent("Fake.app")
        FileManager.default.createFile(atPath: filePath.path, contents: Data())
        #expect(throws: MusicReplacement.ValidationError.applicationRequired) {
            _ = try MusicReplacement.parse(filePath.path)
        }
    }

    @Test("Directory without .app extension throws applicationRequired")
    func parseNonAppPath() throws {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("MRTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        #expect(throws: MusicReplacement.ValidationError.applicationRequired) {
            _ = try MusicReplacement.parse(tmp.path)
        }
    }

    @Test("Missing bundle identifier throws applicationRequired")
    func parseBundleWithoutIdentifier() throws {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("MRTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tmp) }

        // Create a .app directory without Info.plist so Bundle cannot read an identifier
        let appURL = tmp.appendingPathComponent("NoBundleId.app")
        try FileManager.default.createDirectory(
            at: appURL.appendingPathComponent("Contents"),
            withIntermediateDirectories: true
        )
        #expect(throws: MusicReplacement.ValidationError.applicationRequired) {
            _ = try MusicReplacement.parse(appURL.path)
        }
    }

    @Test("Parse blocked App (Music bundle id) throws blockedApplication")
    func parseBlockedApp() throws {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("MRTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tmp) }

        let appURL = try makeFakeApp(
            name: "FakeMusic",
            bundleIdentifier: "com.apple.Music",
            inside: tmp
        )
        #expect(throws: MusicReplacement.ValidationError.blockedApplication) {
            _ = try MusicReplacement.parse(appURL.path)
        }
    }

    @Test("Parse blocked App (iTunes bundle id) throws blockedApplication")
    func parseBlockedItunes() throws {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("MRTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tmp) }

        let appURL = try makeFakeApp(
            name: "FakeiTunes",
            bundleIdentifier: "com.apple.iTunes",
            inside: tmp
        )
        #expect(throws: MusicReplacement.ValidationError.blockedApplication) {
            _ = try MusicReplacement.parse(appURL.path)
        }
    }

    @Test("Parse invalid value (no leading slash) throws unsupportedValue")
    func parseInvalidValue() {
        #expect(throws: MusicReplacement.ValidationError.unsupportedValue) {
            _ = try MusicReplacement.parse("not a path")
        }
    }

    @Test("Parse http URL without host returns nil or throws")
    func parseHTTPWithoutHost() throws {
        // A bare "http://" has no host so it falls through to the absolute-path branch,
        // which also fails because it doesn't start with "/".
        #expect(throws: MusicReplacement.ValidationError.unsupportedValue) {
            _ = try MusicReplacement.parse("http://")
        }
    }
}
