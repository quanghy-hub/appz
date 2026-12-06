import CryptoKit
import Foundation
import Testing

/// Builds throwaway `.app`-shaped bundles so the locator can be exercised without the real
/// app, the host's `fd`, or any network access.
struct FdTestBundle {
    let root: URL
    let bundle: Bundle

    var macOsDirectory: URL {
        root.appendingPathComponent("Contents/MacOS", isDirectory: true)
    }

    var resourcesDirectory: URL {
        root.appendingPathComponent("Contents/Resources", isDirectory: true)
    }

    /// A minimal Mach-O header (64-bit thin magic). The locator only sniffs the magic, so tests
    /// do not need a runnable executable to cover the "file is a real binary" path.
    static let machOMagic = Data([0xCF, 0xFA, 0xED, 0xFE])

    init() throws {
        let fileManager = FileManager.default
        let root = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("FdLocatorTests-\(UUID().uuidString).app", isDirectory: true)
        let macOs = root.appendingPathComponent("Contents/MacOS", isDirectory: true)
        let resources = root.appendingPathComponent("Contents/Resources", isDirectory: true)
        try fileManager.createDirectory(at: macOs, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: resources, withIntermediateDirectories: true)
        let info: [String: Any] = [
            "CFBundleExecutable": "Seek",
            "CFBundleIdentifier": "com.best.seek.tests.fixture",
            "CFBundlePackageType": "APPL",
            "CFBundleName": "Seek"
        ]
        let infoData = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
        try infoData.write(to: root.appendingPathComponent("Contents/Info.plist"))

        guard let bundle = Bundle(url: root) else {
            throw FdFixtureError.notABundle(root)
        }
        self.root = root
        self.bundle = bundle
    }

    /// Writes `fd` into `Contents/MacOS` (where the "Embed fd" build step installs it).
    @discardableResult
    func writeAuxiliaryExecutable(contents: Data = FdTestBundle.machOMagic, mode: Int = 0o755) throws -> URL {
        try write(contents: contents, mode: mode, to: macOsDirectory.appendingPathComponent("fd"))
    }

    /// Writes `fd` into `Contents/Resources/bin` (copy-files/resources destination).
    @discardableResult
    func writeResourceExecutable(contents: Data = FdTestBundle.machOMagic, mode: Int = 0o755) throws -> URL {
        let directory = resourcesDirectory.appendingPathComponent("bin", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return try write(contents: contents, mode: mode, to: directory.appendingPathComponent("fd"))
    }

    @discardableResult
    func write(contents: Data, mode: Int, to url: URL) throws -> URL {
        try contents.write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: url.path)
        return url
    }

    func cleanUp() {
        try? FileManager.default.removeItem(at: root)
    }

    enum FdFixtureError: Error {
        case notABundle(URL)
    }
}

@Suite("FdLocator")
struct FdLocatorTests {
    // MARK: - Resolution order

    @Test func prefersBundledAuxiliaryExecutableOverResources() throws {
        let fixture = try FdTestBundle()
        defer { fixture.cleanUp() }
        let auxiliary = try fixture.writeAuxiliaryExecutable()
        let resource = try fixture.writeResourceExecutable()

        let resolved = try FdLocator.locate(in: fixture.bundle)

        #expect(resolved.path == auxiliary.path)
        #expect(resolved.path != resource.path)
        #expect(resolved.path.hasSuffix(FdLocator.auxiliaryExecutablePath))
    }

    @Test func fallsBackToResourceDestination() throws {
        let fixture = try FdTestBundle()
        defer { fixture.cleanUp() }
        let resource = try fixture.writeResourceExecutable()

        let resolved = try FdLocator.locate(in: fixture.bundle)

        #expect(resolved.path == resource.path)
        #expect(resolved.path.hasSuffix("Contents/Resources/bin/fd"))
    }

    @Test func skipsMissingAuxiliaryAndUsesResource() throws {
        let fixture = try FdTestBundle()
        defer { fixture.cleanUp() }
        let resource = try fixture.writeResourceExecutable()
        // A directory named fd must not be mistaken for the binary.
        try FileManager.default.createDirectory(
            at: fixture.macOsDirectory.appendingPathComponent("fd", isDirectory: true),
            withIntermediateDirectories: true
        )

        let resolved = try FdLocator.locate(in: fixture.bundle)

        #expect(resolved.path == resource.path)
    }

    // MARK: - Typed failures

    @Test func missingBinaryThrowsTypedError() throws {
        let fixture = try FdTestBundle()
        defer { fixture.cleanUp() }

        #expect(throws: FdLocatorError.self) {
            try FdLocator.locate(in: fixture.bundle)
        }

        do {
            _ = try FdLocator.locate(in: fixture.bundle)
            Issue.record("expected FdLocator.locate to throw for an empty bundle")
        } catch let error as FdLocatorError {
            guard case let .missingFromBundle(searched) = error else {
                Issue.record("expected .missingFromBundle, got \(error)")
                return
            }
            #expect(!searched.isEmpty)
            #expect(searched.allSatisfy { $0.path.hasPrefix(fixture.root.path) })
        }
    }

    @Test func nonExecutableBinaryThrowsTypedError() throws {
        let fixture = try FdTestBundle()
        defer { fixture.cleanUp() }
        let url = try fixture.writeAuxiliaryExecutable(mode: 0o644)

        do {
            _ = try FdLocator.locate(in: fixture.bundle)
            Issue.record("expected FdLocator.locate to throw for a non-executable fd")
        } catch let error as FdLocatorError {
            #expect(error == .notExecutable(url))
            #expect(error.offendingURL?.path == url.path)
        }
    }

    @Test func corruptBinaryThrowsTypedError() throws {
        let fixture = try FdTestBundle()
        defer { fixture.cleanUp() }
        // Executable bit set, but the content is not a Mach-O binary (e.g. a truncated download
        // or an HTML error page saved as fd).
        let url = try fixture.writeAuxiliaryExecutable(contents: Data("<html>404</html>".utf8))

        do {
            _ = try FdLocator.locate(in: fixture.bundle)
            Issue.record("expected FdLocator.locate to throw for a corrupt fd")
        } catch let error as FdLocatorError {
            guard case let .corruptBinary(offending, reason) = error else {
                Issue.record("expected .corruptBinary, got \(error)")
                return
            }
            #expect(offending.path == url.path)
            #expect(reason.contains("Mach-O"))
        }
    }

    @Test func emptyBinaryThrowsTypedError() throws {
        let fixture = try FdTestBundle()
        defer { fixture.cleanUp() }
        _ = try fixture.writeAuxiliaryExecutable(contents: Data())

        do {
            _ = try FdLocator.locate(in: fixture.bundle)
            Issue.record("expected FdLocator.locate to throw for an empty fd")
        } catch let error as FdLocatorError {
            guard case .corruptBinary = error else {
                Issue.record("expected .corruptBinary, got \(error)")
                return
            }
        }
    }

    @Test func errorsCarryUserFacingDescription() {
        let url = URL(fileURLWithPath: "/tmp/fd")
        let errors: [FdLocatorError] = [
            .missingFromBundle(searched: [url]),
            .notExecutable(url),
            .corruptBinary(url, reason: "file is empty")
        ]
        for error in errors {
            let description = error.errorDescription ?? ""
            #expect(description.contains("fd"))
            #expect(!(error.recoverySuggestion ?? "").isEmpty)
            #expect(error.localizedDescription == description)
        }
    }

    // MARK: - Host independence

    @Test func candidatesNeverLeaveTheBundle() throws {
        let fixture = try FdTestBundle()
        defer { fixture.cleanUp() }

        let candidates = FdLocator.candidateURLs(in: fixture.bundle)

        #expect(!candidates.isEmpty)
        for candidate in candidates {
            #expect(candidate.path.hasPrefix(fixture.root.path))
            #expect(!candidate.path.contains("homebrew"))
            #expect(!candidate.path.hasPrefix("/usr/local/bin"))
            #expect(!candidate.path.hasPrefix("/opt/"))
            #expect(!candidate.path.contains("Cellar"))
        }
    }

    /// The locator must answer "unavailable" even when the host does have an fd, because the
    /// app bundle is the only accepted source.
    @Test func hostFdIsNeverUsed() throws {
        let fixture = try FdTestBundle()
        defer { fixture.cleanUp() }

        let hostFd = Self.findHostFd()
        let error = #expect(throws: FdLocatorError.self) {
            try FdLocator.locate(in: fixture.bundle)
        }
        #expect(FdLocator.executableURL(in: fixture.bundle) == nil)
        if let hostFd {
            #expect(!(error?.searchedURLs.contains(hostFd) ?? false))
        }
    }

    /// `FdIndexer`'s seam must resolve through the bundle only: on a machine with a Homebrew fd
    /// but no embedded one, it reports "unavailable" instead of pointing at the host binary.
    @Test func indexerSeamIgnoresHostFd() {
        let resolved = FdIndexer.executableURL()

        guard let resolved else { return } // no bundled fd in the test build: nothing to check
        #expect(Self.isInsideAppBundle(resolved), "fd resolved outside the app bundle: \(resolved.path)")
        #expect(resolved != Self.findHostFd())
    }

    // MARK: - Fail fast instead of a silent DFS fallback

    @Test func folderScanFailsFastWithoutBundledFd() async throws {
        let fixture = try FdTestBundle()
        defer { fixture.cleanUp() }
        // Something the in-process walk *could* find: fail-fast must not return it silently.
        try "hello".write(
            to: fixture.root.appendingPathComponent("decoy.txt"),
            atomically: true,
            encoding: .utf8
        )

        let result = await FolderScanService.scan(
            roots: [fixture.root],
            executable: FdLocator.executableURL(in: fixture.bundle),
            allowFallback: false
        )

        #expect(result.entries.isEmpty)
        guard case let .launchFailed(reason)? = result.failure else {
            Issue.record("expected .launchFailed, got \(String(describing: result.failure))")
            return
        }
        #expect(reason.contains("fd"))
        #expect(reason.contains("vendor-fd.sh"))
        #expect(result.failure?.userMessage.isEmpty == false)
    }

    @Test func developmentFallbackStillScansWhenExplicitlyOptedIn() async throws {
        let fixture = try FdTestBundle()
        defer { fixture.cleanUp() }
        // The DFS lists directories only, so give it one to find.
        try FileManager.default.createDirectory(
            at: fixture.root.appendingPathComponent("visible-folder", isDirectory: true),
            withIntermediateDirectories: true
        )

        let result = await FolderScanService.scan(
            roots: [fixture.root],
            executable: nil,
            allowFallback: true
        )

        #expect(result.failure == nil)
        #expect(result.entries.contains { $0.name == "visible-folder" })
    }

    // MARK: - Packaging

    @Test func manifestPinsTheBundledBinary() throws {
        let seekRoot = Self.seekRoot()
        let manifestURL = seekRoot.appendingPathComponent("Resources/fd-manifest.json")
        let manifest = try Self.decodeManifest(at: manifestURL)

        #expect(manifest.name == "fd")
        #expect(manifest.version == "10.5.2")
        #expect(manifest.releaseTag == "v\(manifest.version)")
        #expect(manifest.upstream.contains("github.com/sharkdp/fd"))
        #expect(manifest.license == "MIT")

        // Version ↔ binary path/name: the manifest must describe the file the build embeds.
        #expect(manifest.binary.name == FdLocator.executableName)
        #expect(manifest.binary.path == "Resources/\(FdLocator.resourceSubdirectory)/\(FdLocator.executableName)")
        #expect(manifest.vendorScript == "scripts/vendor-fd.sh")
        #expect(FileManager.default.fileExists(atPath: seekRoot.appendingPathComponent(manifest.vendorScript).path))

        // Both slices are pinned, and the universal binary lists exactly those architectures.
        #expect(Set(manifest.binary.architectures) == Set(["arm64", "x86_64"]))
        #expect(manifest.binary.architectures.count == manifest.slices.count)
        for arch in manifest.binary.architectures {
            #expect(manifest.slices[arch]?.target.contains(arch == "arm64" ? "aarch64" : "x86_64") == true)
            #expect(manifest.slices[arch]?.asset.contains(manifest.version) == true)
            #expect(manifest.slices[arch]?.sha256.count == 64)
            #expect(manifest.slices[arch]?.assetSha256.count == 64)
        }
        #expect(manifest.binary.sha256.count == 64)

        // Licence notice ships with the app and names the same version/URL.
        let licenseURL = seekRoot.appendingPathComponent(manifest.licenseFile)
        let license = try String(contentsOf: licenseURL, encoding: .utf8)
        #expect(license.contains("MIT License"))
        #expect(license.contains("The fd developers"))
        #expect(FileManager.default.fileExists(atPath: licenseURL.path))
        let notice = try String(
            contentsOf: seekRoot.appendingPathComponent("Resources/ThirdPartyNotices/README.md"),
            encoding: .utf8
        )
        #expect(notice.contains(manifest.version))
        #expect(notice.contains(manifest.upstream))
        #expect(notice.contains(manifest.binary.sha256))
    }

    /// Stronger check when the (gitignored) binary is present: it must be byte-identical to the
    /// manifest and be executable. Skipped on a fresh clone until `scripts/vendor-fd.sh` ran.
    @Test func vendoredBinaryMatchesManifestWhenPresent() throws {
        let seekRoot = Self.seekRoot()
        let manifest = try Self.decodeManifest(at: seekRoot.appendingPathComponent("Resources/fd-manifest.json"))
        let binaryURL = seekRoot.appendingPathComponent(manifest.binary.path)
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: binaryURL.path) else { return }
        #expect(fileManager.isExecutableFile(atPath: binaryURL.path))

        let data = try Data(contentsOf: binaryURL)
        let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        #expect(digest == manifest.binary.sha256)
        #expect(data.count == manifest.binary.size)

        // The universal binary must actually carry both slices.
        #expect(data.prefix(4) == Data([0xCA, 0xFE, 0xBA, 0xBE]))
    }

    @Test func buildPhaseEmbedsTheVendoredBinary() throws {
        let projectSpec = try String(
            contentsOf: Self.seekRoot().appendingPathComponent("project.yml"),
            encoding: .utf8
        )
        // The embed step consumes the vendored binary and verifies it against the manifest.
        #expect(projectSpec.contains("Resources/bin/fd"))
        #expect(projectSpec.contains("vendor-fd.sh"))
        // No Homebrew/PATH probing for fd in the packaging step.
        #expect(!projectSpec.contains("brew install fd"))
        #expect(!projectSpec.lowercased().contains("homebrew/bin/fd"))
        #expect(!projectSpec.contains("/usr/local/bin/fd"))
        #expect(!projectSpec.contains("command -v fd"))
    }

    // MARK: - Helpers

    static func seekRoot() -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // SeekTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // seek
    }

    static func decodeManifest(at url: URL) throws -> FdManifest {
        let data = try Data(contentsOf: url)
        return try JSONDecoder().decode(FdManifest.self, from: data)
    }

    static func isInsideAppBundle(_ url: URL) -> Bool {
        url.path.contains(".app/Contents/")
    }

    /// The host's fd, if any — used only to prove it is never chosen.
    static func findHostFd() -> URL? {
        let candidates = ["/opt/homebrew/bin/fd", "/usr/local/bin/fd"]
        return candidates.map(URL.init(fileURLWithPath:)).first {
            FileManager.default.isExecutableFile(atPath: $0.path)
        }
    }
}

/// Shape of `Resources/fd-manifest.json` (only the fields the packaging tests assert).
struct FdManifest: Decodable {
    struct Binary: Decodable {
        let path: String
        let name: String
        let architectures: [String]
        let size: Int
        let sha256: String
    }

    struct Slice: Decodable {
        let target: String
        let asset: String
        let assetSha256: String
        let sha256: String
    }

    let schemaVersion: Int
    let name: String
    let version: String
    let releaseTag: String
    let upstream: String
    let license: String
    let licenseFile: String
    let vendorScript: String
    let binary: Binary
    let slices: [String: Slice]
}
