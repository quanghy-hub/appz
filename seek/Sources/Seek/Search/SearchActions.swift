import AppKit
import AppzFoundation

private let launchLogger = AppLogger.make(category: "Search")

/// What the selected row is, so intents can be dispatched without the view model forwarding
/// its result lists and folder-mode flag into every action.
struct SearchSelection: Equatable {
    var apps: [AppEntry] = []
    var folders: [FolderEntry] = []
    var isFolderMode = false
    var index = 0

    var app: AppEntry? {
        apps.indices.contains(index) ? apps[index] : nil
    }

    var folder: FolderEntry? {
        isFolderMode && folders.indices.contains(index) ? folders[index] : nil
    }
}

/// Result intents (open, reveal, copy path) plus the recent/usage bookkeeping they trigger.
@MainActor
final class SearchActions {
    var onLaunched: (() -> Void)?
    /// Reports a launch failure to the panel so it can stay open with an inline error.
    var onError: ((String) -> Void)?

    private let launcher: @MainActor (AppEntry, @escaping (Error?) -> Void) -> Void
    /// Returns whether the folder actually opened/was revealed; failures keep the panel open.
    private let folderOpener: @MainActor (URL) -> Bool
    private let folderRevealer: @MainActor (URL) -> Bool
    private let pathPasteboardWriter: @MainActor (String) -> Void
    private let usage: UsageStore
    private let folderUsage: UsageStore
    private let recentApps: RecentStore
    private let recentFolders: RecentStore

    init(
        launcher: @escaping @MainActor (AppEntry, @escaping (Error?) -> Void) -> Void,
        folderOpener: @escaping @MainActor (URL) -> Bool,
        folderRevealer: @escaping @MainActor (URL) -> Bool,
        pathPasteboardWriter: @escaping @MainActor (String) -> Void,
        usage: UsageStore,
        folderUsage: UsageStore,
        recentApps: RecentStore,
        recentFolders: RecentStore
    ) {
        self.launcher = launcher
        self.folderOpener = folderOpener
        self.folderRevealer = folderRevealer
        self.pathPasteboardWriter = pathPasteboardWriter
        self.usage = usage
        self.folderUsage = folderUsage
        self.recentApps = recentApps
        self.recentFolders = recentFolders
    }

    /// Confirm (⏎): open the selected app, or the selected folder in folder mode.
    func confirm(_ selection: SearchSelection) {
        if let folder = selection.folder {
            open(folder)
        } else if let app = selection.app {
            launch(app)
        }
    }

    /// ⌘⏎: reveal the selection in Finder.
    func reveal(_ selection: SearchSelection) {
        if let folder = selection.folder {
            reveal(folder)
        } else if let app = selection.app {
            NSWorkspace.shared.activateFileViewerSelecting([app.url])
            onLaunched?()
        }
    }

    func open(_ folder: FolderEntry?) {
        guard let folder else { return }
        guard folderOpener(folder.url) else {
            launchLogger.error("Open failed for folder \(folder.url.path, privacy: .public)")
            onError?("Không mở được thư mục.")
            return
        }
        recordUsage(folder)
        onLaunched?()
    }

    func reveal(_ folder: FolderEntry?) {
        guard let folder else { return }
        guard folderRevealer(folder.url) else {
            launchLogger.error("Reveal failed for folder \(folder.url.path, privacy: .public)")
            onError?("Không hiện được thư mục trong Finder.")
            return
        }
        recordUsage(folder)
        onLaunched?()
    }

    /// Writes the folder path and returns the text that was written (shown as "copied").
    func copyPath(_ folder: FolderEntry?, quoted: Bool) -> String? {
        guard let folder else { return nil }
        let path = quoted ? PathFormatter.shellQuoted(folder.url.path) : folder.url.path
        pathPasteboardWriter(path)
        recordUsage(folder)
        return path
    }

    func launch(_ entry: AppEntry) {
        launcher(entry) { [weak self] error in
            guard let self else { return }
            if Thread.isMainThread {
                MainActor.assumeIsolated {
                    self.handleLaunchCompletion(entry: entry, error: error)
                }
            } else {
                Task { @MainActor in
                    self.handleLaunchCompletion(entry: entry, error: error)
                }
            }
        }
    }

    private func handleLaunchCompletion(entry: AppEntry, error: Error?) {
        if let error {
            launchLogger.error(
                "Launch failed for \(entry.fileName, privacy: .public): \(error.localizedDescription, privacy: .public)"
            )
            onError?(error.localizedDescription)
            return
        }
        recentApps.record(entry.url.path)
        usage.recordLaunch(entry)
        onLaunched?()
    }

    private func recordUsage(_ folder: FolderEntry) {
        recentFolders.record(folder.url.path)
        folderUsage.recordLaunch(AppEntry(bundleURL: folder.url, name: folder.name, bundleID: nil))
    }
}
