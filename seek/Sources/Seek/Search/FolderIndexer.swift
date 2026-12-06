import Foundation
import os.log

private let indexerLogger = Logger(subsystem: "seek", category: "FolderIndexer")

struct FolderScanResult {
    var entries: [FolderEntry]
    var truncated: Bool
    var unreadableRoots: [URL]
    /// Set when the scan did not complete (timeout, crash, cancellation); the UI shows it.
    var failure: FolderScanFailure?
    /// Bounded stderr text from the fd child, kept for diagnostics.
    var diagnostics: String?
}

enum FolderIndexer {
    static let defaultExcludedNames: Set<String> = [
        "node_modules", ".git", ".build", "DerivedData", "Library",
        ".Trash", "venv", ".venv", "__pycache__", "Pods", "build",
        "dist", "target", ".gradle", ".cache", ".npm"
    ]

    // Scans `roots` recursively; returns a deduplicated, sorted list of folder entries.
    // swiftlint:disable:next function_body_length
    static func scan(
        roots: [URL],
        maxDepth: Int = 8,
        maxEntries: Int = 60000,
        excludedNames: Set<String> = FolderIndexer.defaultExcludedNames,
        fileManager: FileManager = .default,
        isCancelled: () -> Bool = { Task.isCancelled }
    ) -> FolderScanResult {
        var seen: Set<String> = []
        var entries: [FolderEntry] = []
        var truncated = false
        var unreadableRoots: [URL] = []

        func resolvedPath(_ url: URL) -> String {
            (try? url.resourceValues(forKeys: [.canonicalPathKey]).canonicalPath)
                ?? url.resolvingSymlinksInPath().path
        }

        func isDir(_ url: URL) -> Bool {
            (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
        }

        func isPkg(_ url: URL) -> Bool {
            (try? url.resourceValues(forKeys: [.isPackageKey]).isPackage) == true
        }

        func add(_ url: URL) -> Bool {
            let canonical = resolvedPath(url)
            guard !seen.contains(canonical) else { return true }
            seen.insert(canonical)
            entries.append(FolderEntry(name: url.lastPathComponent, url: url))
            if entries.count >= maxEntries {
                truncated = true; return false
            }
            return true
        }

        var cancelled = false

        func walk(_ url: URL, depth: Int) {
            guard depth > 0, !truncated, !cancelled else { return }
            if isCancelled() {
                cancelled = true
                return
            }
            let children: [URL]
            do {
                children = try fileManager.contentsOfDirectory(
                    at: url,
                    includingPropertiesForKeys: [
                        .isDirectoryKey, .isPackageKey, .isSymbolicLinkKey, .canonicalPathKey
                    ],
                    options: [.skipsHiddenFiles]
                )
            } catch { return }

            for child in children {
                guard !truncated, !cancelled else { return }
                if isCancelled() {
                    cancelled = true
                    return
                }
                let name = child.lastPathComponent
                if name.hasPrefix(".") {
                    continue
                }
                guard isDir(child) else { continue }
                if isPkg(child) {
                    continue
                }
                if excludedNames.contains(name) {
                    continue
                }
                if seen.contains(resolvedPath(child)) {
                    continue
                }
                guard add(child) else { return }
                walk(child, depth: depth - 1)
            }
        }

        for root in roots {
            guard !truncated, !cancelled else { break }
            if isCancelled() {
                cancelled = true
                break
            }
            var isDirectory: ObjCBool = false
            guard fileManager.fileExists(atPath: root.path, isDirectory: &isDirectory),
                  isDirectory.boolValue else { continue }
            guard fileManager.isReadableFile(atPath: root.path) else {
                unreadableRoots.append(root)
                indexerLogger.error("FolderIndexer: unreadable root \(root.path, privacy: .private)")
                continue
            }
            let canonical = resolvedPath(root)
            if seen.contains(canonical) {
                continue
            }
            seen.insert(canonical)
            entries.append(FolderEntry(name: root.lastPathComponent, url: root))
            if entries.count >= maxEntries {
                truncated = true; break
            }
            walk(root, depth: maxDepth - 1)
        }

        entries.sort {
            let cmp = $0.name.localizedCaseInsensitiveCompare($1.name)
            if cmp != .orderedSame {
                return cmp == .orderedAscending
            }
            return $0.url.path < $1.url.path
        }
        return FolderScanResult(
            entries: entries,
            truncated: truncated || cancelled,
            unreadableRoots: unreadableRoots,
            failure: cancelled ? .cancelled : nil,
            diagnostics: nil
        )
    }
}
