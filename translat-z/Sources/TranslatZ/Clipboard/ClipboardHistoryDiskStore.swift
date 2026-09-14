import AppKit
import Foundation

enum ClipboardHistoryManifestLoadResult {
    case missing
    case loaded([ClipboardHistoryItem])
    case unreadable(String)
    case corrupt(String)
}

final class ClipboardHistoryDiskStore: @unchecked Sendable {
    private let storageDirectory: URL
    private let imageDirectory: URL
    private let manifestURL: URL
    private let fileManager: FileManager
    private let ioQueue = DispatchQueue(label: "com.best.translatz.clipboardhistory.io", qos: .utility)

    init(storageDirectory: URL? = nil, fileManager: FileManager = .default) {
        self.fileManager = fileManager

        if let storageDirectory {
            self.storageDirectory = storageDirectory
        } else {
            let baseURL = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? fileManager.temporaryDirectory
            self.storageDirectory = baseURL.appendingPathComponent("TranslatZ/ClipboardHistory", isDirectory: true)
        }

        imageDirectory = self.storageDirectory.appendingPathComponent("Images", isDirectory: true)
        manifestURL = self.storageDirectory.appendingPathComponent("manifest.json")
    }

    func waitForWriteToComplete() {
        ioQueue.sync {}
    }

    func createDirectories() -> ClipboardHistoryPersistenceIssue? {
        do {
            try fileManager.createDirectory(at: imageDirectory, withIntermediateDirectories: true)
            return nil
        } catch {
            return .storageDirectoryUnavailable(error.localizedDescription)
        }
    }

    func loadManifest() -> ClipboardHistoryManifestLoadResult {
        guard fileManager.fileExists(atPath: manifestURL.path) else {
            return .missing
        }

        let data: Data
        do {
            data = try Data(contentsOf: manifestURL)
        } catch {
            return .unreadable(error.localizedDescription)
        }

        do {
            let items = try JSONDecoder.clipboardHistory.decode([ClipboardHistoryItem].self, from: data)
            return .loaded(items)
        } catch {
            backupCorruptManifest()
            return .corrupt(error.localizedDescription)
        }
    }

    func writeManifest(
        items: [ClipboardHistoryItem],
        completion: (@MainActor @Sendable (ClipboardHistoryPersistenceIssue?) -> Void)? = nil
    ) -> ClipboardHistoryPersistenceIssue? {
        if let directoryIssue = createDirectories() {
            return directoryIssue
        }

        let encodedData: Data
        do {
            encodedData = try JSONEncoder.clipboardHistory.encode(items)
        } catch {
            return .manifestWriteFailed(error.localizedDescription)
        }

        let manifestURL = manifestURL
        ioQueue.async {
            do {
                try encodedData.write(to: manifestURL, options: .atomic)
                Task { @MainActor in
                    completion?(nil)
                }
            } catch {
                Task { @MainActor in
                    completion?(.manifestWriteFailed(error.localizedDescription))
                }
            }
        }

        return nil
    }

    func image(for fileName: String) -> NSImage? {
        NSImage(contentsOf: imageURL(for: fileName))
    }

    func thumbnail(for fileName: String, maxPixelSize: CGFloat) -> NSImage? {
        ClipboardImageThumbnailLoader.thumbnail(
            at: imageURL(for: fileName),
            maxPixelSize: maxPixelSize
        )
    }

    func imageData(for fileName: String) -> Data? {
        try? Data(contentsOf: imageURL(for: fileName))
    }

    func writeImageData(_ data: Data, fileName: String) throws {
        _ = createDirectories()
        try data.write(to: imageURL(for: fileName), options: .atomic)
    }

    func imageExists(fileName: String) -> Bool {
        fileManager.fileExists(atPath: imageURL(for: fileName).path)
    }

    func storedImageURL(for fileName: String) -> URL {
        imageURL(for: fileName)
    }

    func removeImageFile(fileName: String) -> ClipboardHistoryPersistenceIssue? {
        do {
            try fileManager.removeItem(at: imageURL(for: fileName))
            return nil
        } catch {
            return .imageCleanupFailed(error.localizedDescription)
        }
    }

    func displayName(atPath path: String) -> String {
        fileManager.displayName(atPath: path)
    }

    private func imageURL(for fileName: String) -> URL {
        imageDirectory.appendingPathComponent(fileName)
    }

    func cleanupOrphanedImages(validImageNames: Set<String>) {
        let imageDir = imageDirectory
        ioQueue.async {
            let fm = FileManager.default
            guard let enumerator = fm.enumerator(at: imageDir, includingPropertiesForKeys: nil) else { return }
            for case let fileURL as URL in enumerator {
                let fileName = fileURL.lastPathComponent
                if !validImageNames.contains(fileName) {
                    try? fm.removeItem(at: fileURL)
                }
            }
        }
    }

    private func backupCorruptManifest() {
        let formatter = ISO8601DateFormatter()
        let timestamp = formatter.string(from: Date()).replacingOccurrences(of: ":", with: "-")
        let backupURL = storageDirectory.appendingPathComponent("manifest.corrupt-\(timestamp).json")
        try? fileManager.copyItem(at: manifestURL, to: backupURL)
    }
}
