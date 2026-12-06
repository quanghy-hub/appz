import Foundation
import os.log

private let fdLogger = Logger(subsystem: "seek", category: "FdIndexer")

/// Entry points and argument construction for the bundled `fd` folder index.
///
/// The blocking/streaming process plumbing lives in `FdIndexerRunner.swift`, result
/// assembly in `FdIndexerResult.swift` and NUL-record decoding in `FdIndexerParsing.swift`.
enum FdIndexer {
    /// Upper bound on how long a single fd run may take before it is terminated.
    static let defaultTimeout: TimeInterval = 10
    /// How long a terminated fd gets before it is killed with SIGKILL.
    static let killGrace: TimeInterval = 0.5
    /// Upper bound on captured stderr kept for diagnostics.
    static let diagnosticsLimit = 2000

    typealias Run = @Sendable (URL, [String], Int) throws -> FdRunOutput

    private static let packageGlobs: [String] = [
        "*.app",
        "*.bundle",
        "*.framework",
        "*.xcodeproj",
        "*.xcworkspace",
        "*.photoslibrary"
    ]

    /// Resolves the bundled `fd` (path resolution lives in `FdLocator`; the host's PATH and
    /// Homebrew prefixes are never consulted). `nil` means "this build has no usable fd".
    static func executableURL(
        candidates: [URL]? = nil,
        fileManager: FileManager = .default
    ) -> URL? {
        if let candidates {
            return candidates.first { fileManager.isExecutableFile(atPath: $0.path) }
        }
        do {
            return try FdLocator.locate(fileManager: fileManager)
        } catch {
            fdLogger.error("fd unavailable: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    /// Resolves symlinks and drops duplicates: `/tmp/x` and `/private/tmp/x` become one root.
    static func normalizedRoots(_ roots: [URL]) -> [URL] {
        var seen = Set<String>()
        var result: [URL] = []
        result.reserveCapacity(roots.count)
        for root in roots {
            let resolved = root.resolvingSymlinksInPath()
            let key = resolved.standardizedFileURL.path
            if seen.insert(key).inserted {
                result.append(resolved)
            }
        }
        return result
    }

    static func arguments(
        roots: [URL],
        maxDepth: Int,
        maxResults: Int,
        excludedNames: Set<String>
    ) -> [String] {
        var args: [String] = [
            "--no-ignore",
            "--absolute-path",
            "--color", "never",
            "--print0",
            "--max-depth", String(maxDepth),
            "--max-results", String(maxResults),
            "--type", "f",
            "--type", "d"
        ]
        for name in excludedNames.sorted() {
            args.append("--exclude")
            args.append(name)
        }
        for glob in packageGlobs {
            args.append("--exclude")
            args.append(glob)
        }
        args.append(".")
        // `--` keeps a root that starts with "-" from being read as a flag.
        args.append("--")
        for root in roots {
            args.append(root.path)
        }
        return args
    }

    // MARK: - Synchronous seam

    /// Blocking scan used by tests (and any caller already off the main thread).
    ///
    /// Returns `nil` **only** when fd is not available. Failures are reported in
    /// `FolderScanResult.failure` together with whatever records were produced.
    static func scan(
        roots: [URL],
        maxDepth: Int = 7,
        maxEntries: Int = 100_000,
        excludedNames: Set<String> = FolderIndexer.defaultExcludedNames,
        executable: URL? = FdIndexer.executableURL(),
        run: Run = FdIndexer.runProcess
    ) -> FolderScanResult? {
        guard let executable else { return nil }
        let normalized = normalizedRoots(roots)
        guard !normalized.isEmpty else {
            return FolderScanResult(entries: [], truncated: false, unreadableRoots: [])
        }
        let args = arguments(
            roots: normalized,
            maxDepth: maxDepth,
            maxResults: maxEntries,
            excludedNames: excludedNames
        )
        do {
            let output = try run(executable, args, maxEntries)
            return result(
                records: output.records,
                roots: normalized,
                maxEntries: maxEntries,
                truncated: output.truncated,
                failure: output.failure,
                diagnostics: output.diagnostics
            )
        } catch {
            return result(
                records: [],
                roots: normalized,
                maxEntries: maxEntries,
                truncated: false,
                failure: failure(from: error)
            )
        }
    }

    private static func failure(from error: Error) -> FolderScanFailure {
        switch error {
        case FdError.timedOut:
            .timedOut
        case FdError.cancelled:
            .cancelled
        case let FdError.processFailed(status):
            .failed(status: status)
        default:
            .launchFailed(error.localizedDescription)
        }
    }
}
