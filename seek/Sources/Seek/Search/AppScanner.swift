import AppzFoundation
import Foundation

private let scannerLogger = AppLogger.make(category: "AppScanner")

enum AppScanner {
    static let defaultRoots: [URL] = [
        URL(fileURLWithPath: "/Applications"),
        URL(fileURLWithPath: "/Applications/Utilities"),
        URL(fileURLWithPath: "/System/Applications"),
        URL(fileURLWithPath: "/System/Applications/Utilities"),
        // Safari thật nằm ở đây; /Applications/Safari.app chỉ là symlink và không được liệt kê.
        URL(fileURLWithPath: "/System/Cryptexes/App/System/Applications"),
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications")
    ]

    static func scan(roots: [URL] = AppScanner.defaultRoots, maxDepth: Int = 2) -> [AppEntry] {
        var seen = Set<String>()
        var entries: [AppEntry] = []
        for root in roots {
            guard !Task.isCancelled else { break }
            for entry in collect(in: root, depth: 0, maxDepth: maxDepth) {
                // Dedupe by path: the same bundle seen via two roots is one app even
                // when one sighting carries a bundleID and the other does not.
                guard seen.insert(entry.url.path).inserted else { continue }
                entries.append(entry)
            }
        }
        return entries.sorted {
            $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    private static func collect(in directory: URL, depth: Int, maxDepth: Int) -> [AppEntry] {
        let items: [URL]
        do {
            items = try FileManager.default.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            )
        } catch {
            scannerLogger.warning("AppScanner: unreadable root \(directory.path, privacy: .private): \(error.localizedDescription, privacy: .public)")
            return []
        }

        var found: [AppEntry] = []
        for item in items {
            guard !Task.isCancelled else { return found }
            if item.pathExtension == "app" {
                // Load the bundle once: the ghost check and the entry's bundle ID share it.
                let bundle = Bundle(url: item)
                if isGhostBundle(bundle) {
                    scannerLogger.debug("AppScanner: skipping ghost bundle (no executable) \(item.path, privacy: .private)")
                } else {
                    found.append(AppEntry(bundleURL: item, bundle: bundle))
                }
            } else if depth < maxDepth, isDirectory(item.resolvingSymlinksInPath()) {
                found += collect(in: item, depth: depth + 1, maxDepth: maxDepth)
            }
        }
        return found
    }

    /// Returns `true` for App Store iOS-wrapper bundles: they have a bundle identifier
    /// but no executable (or the executable file does not exist on disk).
    /// Bare `.app` directories with no Info.plist (bundleIdentifier == nil) are NOT skipped.
    private static func isGhostBundle(_ bundle: Bundle?) -> Bool {
        guard let bundle,
              bundle.bundleIdentifier != nil
        else {
            return false
        }
        guard let execURL = bundle.executableURL else {
            return true
        }
        return !FileManager.default.fileExists(atPath: execURL.path)
    }

    private static func isDirectory(_ url: URL) -> Bool {
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) && isDir.boolValue
    }
}
