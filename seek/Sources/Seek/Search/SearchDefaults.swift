import AppKit
import Foundation

/// Defaults for `SearchViewModel`'s injected collaborators, so the init signature stays a
/// list of seams instead of a wall of closures.
enum SearchDefaults {
    static var runningProvider: @MainActor () -> [AppEntry] {
        { RunningApps.current(limit: SearchLimits.runningAppsLimit) }
    }

    static var appScanner: @Sendable () async -> [AppEntry] {
        { await AppScanService.scan() }
    }

    static var launcher: @MainActor (AppEntry, @escaping (Error?) -> Void) -> Void {
        { entry, completion in
            NSWorkspace.shared.openApplication(
                at: entry.url, configuration: NSWorkspace.OpenConfiguration()
            ) { _, error in completion(error) }
        }
    }

    static var folderScanner: @Sendable ([URL]) async -> FolderScanResult {
        { roots in await FolderScanService.scan(roots: roots) }
    }

    static var folderRoots: @MainActor () -> [URL] {
        { SeekSettings.defaultFolderRoots(home: NSHomeDirectory()).folderURLs }
    }

    static var folderOpener: @MainActor (URL) -> Void {
        { NSWorkspace.shared.open($0) }
    }

    static var folderRevealer: @MainActor (URL) -> Void {
        { NSWorkspace.shared.activateFileViewerSelecting([$0]) }
    }

    /// Checked variants: report whether the open/reveal actually happened, so a failure can
    /// keep the panel open (mirroring the app-launch path) instead of dismissing silently.
    static var folderOpenerChecked: @MainActor (URL) -> Bool {
        // `NSWorkspace.open` is fire-and-forget here (no synchronous result), so treat a
        // still-existing folder as opened; a vanished/unmounted path is the failure case.
        { url in
            NSWorkspace.shared.open(url)
            return FileManager.default.fileExists(atPath: url.path)
        }
    }

    static var folderRevealerChecked: @MainActor (URL) -> Bool {
        { url in
            NSWorkspace.shared.activateFileViewerSelecting([url])
            return FileManager.default.fileExists(atPath: url.path)
        }
    }

    static var pathPasteboardWriter: @MainActor (String) -> Void {
        { path in
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(path, forType: .string)
        }
    }
}

/// `[String]` folder-root paths as directory URLs (used by the defaults and the app delegate).
extension [String] {
    var folderURLs: [URL] {
        map { URL(fileURLWithPath: $0, isDirectory: true) }
    }
}
