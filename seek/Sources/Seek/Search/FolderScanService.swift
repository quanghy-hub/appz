import Foundation

/// Folder scanning policy.
///
/// `fd` is the only supported scanner and it ships **inside** `Seek.app` (`FdLocator`), so a
/// build without it is a packaging error: report it to the user instead of silently walking the
/// tree in-process, which blocks for minutes on a large home directory.
enum FolderScanService {
    static func scan(
        roots: [URL],
        executable: URL? = FdIndexer.executableURL()
    ) async -> FolderScanResult {
        if let executable,
           let result = await FdIndexer.scanAsync(roots: roots, executable: executable)
        {
            return result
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
            )
        )
    }
}
