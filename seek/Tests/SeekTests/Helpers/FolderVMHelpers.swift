import Foundation

// MARK: - Capture boxes (avoid inout + escaping closure clash)

@MainActor
final class URLCapture {
    var values: [URL] = []
}

@MainActor
final class StringCapture {
    var values: [String] = []
}

// MARK: - Factory

@MainActor
func makeFolderVM(
    defaults: UserDefaults,
    folderEntries: [FolderEntry] = [],
    folderRoots: [URL] = [],
    opened: URLCapture,
    revealed: URLCapture,
    pasted: StringCapture,
    folderUsage: UsageStore? = nil
) -> SearchViewModel {
    let openCapture = { @MainActor (url: URL) in opened.values.append(url) }
    let revealCapture = { @MainActor (url: URL) in revealed.values.append(url) }
    let pasteCapture = { @MainActor (s: String) in pasted.values.append(s) }

    let usage = UsageStore(defaults: defaults)
    let fu = folderUsage ?? UsageStore(defaults: defaults, key: "seek.folderUsage")

    return SearchViewModel(
        usage: usage,
        runningProvider: { [] },
        scanner: { [] },
        launcher: { _, completion in completion(nil) },
        folderScanner: { _ in
            FolderScanResult(entries: folderEntries, truncated: false, unreadableRoots: [])
        },
        folderRootsProvider: { folderRoots },
        folderOpener: openCapture,
        folderRevealer: revealCapture,
        pathPasteboardWriter: pasteCapture,
        home: "/Users/testuser",
        folderUsage: fu
    )
}
