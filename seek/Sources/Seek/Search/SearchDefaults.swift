import AppKit
import Foundation

/// Defaults for `SearchViewModel`'s injected collaborators, so the init signature stays a
/// list of seams instead of a wall of closures.
enum SearchDefaults {
    static var runningProvider: @MainActor () -> [AppEntry] {
        { RunningApps.current(limit: 30) }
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
        {
            SeekSettings.defaultFolderRoots(home: NSHomeDirectory())
                .map { URL(fileURLWithPath: $0, isDirectory: true) }
        }
    }

    static var folderOpener: @MainActor (URL) -> Void {
        { NSWorkspace.shared.open($0) }
    }

    static var folderRevealer: @MainActor (URL) -> Void {
        { NSWorkspace.shared.activateFileViewerSelecting([$0]) }
    }

    static var pathPasteboardWriter: @MainActor (String) -> Void {
        { path in
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(path, forType: .string)
        }
    }
}
