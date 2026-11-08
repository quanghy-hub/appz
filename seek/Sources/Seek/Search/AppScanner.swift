import Foundation
import os.log

private let scannerLogger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "Seek", category: "scanner")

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
            for entry in collect(in: root, depth: 0, maxDepth: maxDepth) {
                guard seen.insert(entry.id).inserted else { continue }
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
            if item.pathExtension == "app" {
                if isGhostBundle(item) {
                    scannerLogger.debug("AppScanner: skipping ghost bundle (no executable) \(item.path, privacy: .private)")
                } else {
                    found.append(makeEntry(url: item))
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
    private static func isGhostBundle(_ url: URL) -> Bool {
        guard let bundle = Bundle(url: url),
              bundle.bundleIdentifier != nil
        else {
            return false
        }
        guard let execURL = bundle.executableURL else {
            return true
        }
        return !FileManager.default.fileExists(atPath: execURL.path)
    }

    private static func makeEntry(url: URL) -> AppEntry {
        let display = FileManager.default.displayName(atPath: url.path)
        let name = display.hasSuffix(".app") ? String(display.dropLast(4)) : display
        return AppEntry(
            name: name,
            fileName: url.deletingPathExtension().lastPathComponent,
            url: url,
            bundleID: Bundle(url: url)?.bundleIdentifier
        )
    }

    private static func isDirectory(_ url: URL) -> Bool {
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) && isDir.boolValue
    }
}
