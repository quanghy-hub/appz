import Foundation
import os.log

private let fdResultLogger = Logger(subsystem: "seek", category: "FdIndexer")

extension FdIndexer {
    // MARK: - Result assembly

    /// Turns raw fd records (NUL-separated, directories suffixed with "/") plus the scanned
    /// roots into a deduplicated, sorted result.
    static func result(
        records: [String],
        roots: [URL],
        maxEntries: Int,
        truncated: Bool,
        failure: FolderScanFailure? = nil,
        diagnostics: String? = nil,
        fileManager: FileManager = .default
    ) -> FolderScanResult {
        var seen: Set<String> = []
        var entries: [FolderEntry] = []
        var unreadableRoots: [URL] = []
        var isTruncated = truncated

        for root in roots {
            var isDir: ObjCBool = false
            guard fileManager.fileExists(atPath: root.path, isDirectory: &isDir),
                  isDir.boolValue
            else {
                continue
            }
            guard fileManager.isReadableFile(atPath: root.path) else {
                unreadableRoots.append(root)
                continue
            }
            let std = root.standardized.path
            if seen.insert(std).inserted {
                entries.append(FolderEntry(name: root.lastPathComponent, url: root, isDirectory: true))
            }
            if root.path != std {
                seen.insert(root.path)
            }
        }

        for record in records where !record.isEmpty {
            let isDir = record.hasSuffix("/")
            let clean = (isDir && record != "/") ? String(record.dropLast()) : record
            guard !clean.isEmpty else { continue }
            if seen.insert(clean).inserted {
                let url = URL(fileURLWithPath: clean, isDirectory: isDir)
                entries.append(FolderEntry(name: url.lastPathComponent, url: url, isDirectory: isDir))
                if entries.count >= maxEntries {
                    isTruncated = true
                    break
                }
            }
        }

        entries.sort {
            if $0.normalizedName != $1.normalizedName {
                return $0.normalizedName < $1.normalizedName
            }
            return $0.url.path < $1.url.path
        }

        if let diagnostics, !diagnostics.isEmpty {
            fdResultLogger.error("fd diagnostics: \(diagnostics, privacy: .private)")
        }

        return FolderScanResult(
            entries: entries,
            truncated: isTruncated,
            unreadableRoots: unreadableRoots,
            failure: failure,
            diagnostics: diagnostics
        )
    }
}
