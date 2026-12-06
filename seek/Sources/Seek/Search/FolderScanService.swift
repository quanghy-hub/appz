import Foundation

/// Folder scanning policy.
///
/// `fd` is the only supported scanner and it ships **inside** `Seek.app` (`FdLocator`), so a
/// build without it is a packaging error: report it to the user instead of silently walking the
/// tree in-process, which blocks for minutes on a large home directory.
///
/// The in-process DFS (`FolderIndexer`) survives only for development builds that opted out of
/// the embed step (`SEEK_SKIP_FD_EMBED=1` at build time, then `SEEK_ALLOW_FD_FALLBACK=1` at run
/// time). Nothing in the release path sets either flag.
enum FolderScanService {
    /// Runtime twin of the build-time `SEEK_SKIP_FD_EMBED` opt-out.
    static var allowDevelopmentFallback: Bool {
        ProcessInfo.processInfo.environment["SEEK_ALLOW_FD_FALLBACK"] == "1"
    }

    static func scan(
        roots: [URL],
        executable: URL? = FdIndexer.executableURL(),
        allowFallback: Bool = allowDevelopmentFallback
    ) async -> FolderScanResult {
        if let executable,
           let result = await FdIndexer.scanAsync(roots: roots, executable: executable)
        {
            return result
        }
        if allowFallback {
            return FolderIndexer.scan(roots: roots)
        }
        // Surfaced as `folderScanStatus` by `FolderScanCoordinator.apply`.
        return FolderScanResult(
            entries: [],
            truncated: false,
            unreadableRoots: [],
            failure: .launchFailed(
                executable == nil
                    ? "fd is not bundled in Seek.app (run scripts/vendor-fd.sh and rebuild)"
                    : "fd could not be launched"
            ),
            diagnostics: nil
        )
    }
}
