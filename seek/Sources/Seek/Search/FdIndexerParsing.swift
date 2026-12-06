import Foundation

extension FdIndexer {
    /// Splits NUL-separated fd stdout into records and assembles the final result.
    static func parse(
        _ output: Data,
        roots: [URL],
        maxEntries: Int,
        fileManager: FileManager = .default
    ) -> FolderScanResult {
        let chunks = output.split(separator: 0)
        let records = chunks.compactMap { String(data: $0, encoding: .utf8) }
        return result(
            records: records,
            roots: roots,
            maxEntries: maxEntries,
            truncated: chunks.count >= maxEntries,
            fileManager: fileManager
        )
    }
}
