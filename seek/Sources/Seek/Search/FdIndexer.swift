import AppzFoundation
import Foundation

private let fdLogger = AppLogger.make(category: "FdIndexer")

/// Entry points and argument construction for the bundled `fd` folder index.
///
/// The streaming process plumbing lives in `FdIndexerRunner.swift` and result
/// assembly in `FdIndexerResult.swift`.
enum FdIndexer {
    /// Upper bound on how long a single fd run may take before it is terminated.
    static let defaultTimeout: TimeInterval = 10
    /// How long a terminated fd gets before it is killed with SIGKILL.
    static let killGrace: TimeInterval = 0.5
    /// Upper bound on captured stderr kept for diagnostics.
    static let diagnosticsLimit = 2000
    /// Default `fd --max-depth` for a scan.
    static let defaultMaxDepth = 7
    /// Default cap on captured entries per scan.
    static let defaultMaxEntries = 100_000

    /// Directory names never descended into (passed to fd as `--exclude`).
    static let defaultExcludedNames: Set<String> = [
        "node_modules", ".git", ".build", "DerivedData", "Library",
        ".Trash", "venv", ".venv", "__pycache__", "Pods", "build",
        "dist", "target", ".gradle", ".cache", ".npm"
    ]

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
    static func executableURL(fileManager: FileManager = .default) -> URL? {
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
}
