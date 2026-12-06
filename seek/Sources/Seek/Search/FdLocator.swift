import Foundation

/// Typed failures produced while resolving the `fd` binary that ships inside `Seek.app`.
///
/// Every case is a **packaging** defect, not a runtime condition: the app bundle is expected to
/// carry its own `fd`, so nothing here is recoverable by looking at the host machine.
enum FdLocatorError: Error, Equatable, Sendable {
    /// No `fd` in any of the bundle's documented locations.
    case missingFromBundle(searched: [URL])
    /// The file is there but not executable (wrong mode, quarantined, truncated copy…).
    case notExecutable(URL)
    /// The file is not a usable Mach-O executable (empty, HTML error page, truncated download…).
    case corruptBinary(URL, reason: String)

    /// Paths that were checked, for logs and the packaging test.
    var searchedURLs: [URL] {
        if case let .missingFromBundle(searched) = self {
            return searched
        }
        return []
    }

    /// Path of the offending binary, when the failure is about a file that exists.
    var offendingURL: URL? {
        switch self {
        case .missingFromBundle: nil
        case let .notExecutable(url): url
        case let .corruptBinary(url, _): url
        }
    }
}

extension FdLocatorError: LocalizedError {
    var errorDescription: String? {
        switch self {
        case let .missingFromBundle(searched):
            let list = searched.map(\.path).joined(separator: ", ")
            return "fd is not bundled in the app (\(list))"
        case let .notExecutable(url):
            return "bundled fd is not executable: \(url.path)"
        case let .corruptBinary(url, reason):
            return "bundled fd is not a usable binary: \(url.path) (\(reason))"
        }
    }

    var failureReason: String? {
        switch self {
        case .missingFromBundle:
            "Seek ships its own fd; the copy step did not run for this build."
        case .notExecutable:
            "The embedded file lost its executable bit or was replaced by a copy."
        case .corruptBinary:
            "The embedded file is not the release binary recorded in Resources/fd-manifest.json."
        }
    }

    var recoverySuggestion: String? {
        "Re-vendor fd with `scripts/vendor-fd.sh <version>` (see README → Bundled fd) and rebuild Seek."
    }
}

/// Resolves the bundled `fd` executable.
///
/// Path resolution only — this type never shells out, never reads the host's `PATH`, and never
/// probes Homebrew prefixes. The host's `fd` is irrelevant: a build either embeds the pinned
/// binary or it is broken, and the caller gets a typed error instead of a silent fallback.
///
/// Resolution order, all inside the app bundle:
/// 1. `Contents/MacOS/fd` — auxiliary executable, where the "Embed fd" build step installs it.
/// 2. `Contents/Resources/bin/fd` — copy-files/resources destination.
/// 3. `Contents/Resources/fd` — flat resources destination.
enum FdLocator {
    /// File name of the binary inside the bundle.
    static let executableName = "fd"
    /// Subdirectory used by the resources/copy-files destination.
    static let resourceSubdirectory = "bin"
    /// Bundle-relative path used by the "Embed fd" build step and by the packaging test.
    static let auxiliaryExecutablePath = "Contents/MacOS/fd"
    /// Manifest that pins the version and checksums of the vendored binary.
    static let manifestResourceName = "fd-manifest"

    /// Candidate locations for the bundled binary, most authoritative first.
    ///
    /// Pure path computation: no file system access, so tests (and logs) can assert that no
    /// candidate escapes the bundle.
    static func candidateURLs(in bundle: Bundle = .main) -> [URL] {
        var paths: [String] = []
        if let auxiliary = bundle.url(forAuxiliaryExecutable: executableName) {
            paths.append(auxiliary.path)
        }
        if let resources = bundle.resourceURL?.path {
            paths.append("\(resources)/\(resourceSubdirectory)/\(executableName)")
            paths.append("\(resources)/\(executableName)")
        }
        // A bundle with no physical layout (e.g. built in memory) still gets an answer.
        if paths.isEmpty {
            paths.append("\(bundle.bundleURL.path)/\(auxiliaryExecutablePath)")
        }
        var seen = Set<String>()
        return paths
            .filter { seen.insert($0).inserted }
            .map { URL(fileURLWithPath: $0, isDirectory: false) }
    }

    /// Resolves and validates the bundled `fd`.
    ///
    /// - Throws: `FdLocatorError` — `.missingFromBundle` when nothing exists, `.notExecutable`
    ///   when the file cannot be executed, `.corruptBinary` when it is not a Mach-O executable.
    static func locate(
        in bundle: Bundle = .main,
        fileManager: FileManager = .default
    ) throws -> URL {
        let candidates = candidateURLs(in: bundle)
        for candidate in candidates {
            var isDirectory: ObjCBool = false
            guard fileManager.fileExists(atPath: candidate.path, isDirectory: &isDirectory) else {
                continue
            }
            // A directory named fd is not a binary: keep looking further down the list.
            guard !isDirectory.boolValue else { continue }
            try validate(candidate, fileManager: fileManager)
            return candidate
        }
        throw FdLocatorError.missingFromBundle(searched: candidates)
    }

    /// Non-throwing convenience for call sites that only ask "is fd usable?".
    ///
    /// The typed error is dropped, so prefer `locate(in:)` wherever the user can be told what
    /// went wrong (a missing bundled binary is a packaging bug, not a normal state).
    static func executableURL(
        in bundle: Bundle = .main,
        fileManager: FileManager = .default
    ) -> URL? {
        try? locate(in: bundle, fileManager: fileManager)
    }

    /// Checks that `url` is an executable Mach-O file.
    static func validate(_ url: URL, fileManager: FileManager = .default) throws {
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: url.path, isDirectory: &isDirectory) else {
            throw FdLocatorError.missingFromBundle(searched: [url])
        }
        guard !isDirectory.boolValue else {
            throw FdLocatorError.corruptBinary(url, reason: "expected a file, found a directory")
        }
        guard fileManager.isExecutableFile(atPath: url.path) else {
            throw FdLocatorError.notExecutable(url)
        }
        let attributes = try? fileManager.attributesOfItem(atPath: url.path)
        let size = (attributes?[.size] as? NSNumber)?.intValue ?? 0
        guard size > 0 else {
            throw FdLocatorError.corruptBinary(url, reason: "file is empty")
        }
        try machOHeader(at: url)
    }

    /// Mach-O magics accepted as "this is a real executable": universal (fat) and both 32/64-bit
    /// thin binaries, in either endianness.
    private static let machOMagics: Set<UInt32> = [
        0xCAFE_BABE, // universal, big-endian header
        0xBEBA_FECA, // universal, little-endian header
        0xFEED_FACE, // 32-bit thin
        0xCEFA_EDFE,
        0xFEED_FACF, // 64-bit thin
        0xCFFA_EDFE
    ]

    private static func machOHeader(at url: URL) throws {
        let handle = try? FileHandle(forReadingFrom: url)
        guard let handle else {
            throw FdLocatorError.corruptBinary(url, reason: "file could not be opened")
        }
        defer { try? handle.close() }
        let header = try? handle.read(upToCount: 4)
        guard let header, header.count == 4 else {
            throw FdLocatorError.corruptBinary(url, reason: "file is too short to be a binary")
        }
        let magic = header.withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) }
        guard machOMagics.contains(magic) else {
            throw FdLocatorError.corruptBinary(url, reason: "not a Mach-O executable")
        }
    }
}
