import AppKit
import Foundation
import os.log

private let clipboardLog = OSLog(
    subsystem: Bundle.main.bundleIdentifier ?? "com.best.translatz",
    category: "clipboard"
)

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
    private let pendingLock = NSLock()
    private var pendingImageData: [String: Data] = [:]
    private var isQueueSuspended = false
    private var _simulateImageWriteFailure = false
    var simulateImageWriteFailure: Bool {
        get {
            pendingLock.lock()
            defer { pendingLock.unlock() }
            return _simulateImageWriteFailure
        }
        set {
            pendingLock.lock()
            defer { pendingLock.unlock() }
            _simulateImageWriteFailure = newValue
        }
    }

    init(storageDirectory: URL? = nil, fileManager: FileManager = .default) {
        self.fileManager = fileManager

        if let storageDirectory {
            self.storageDirectory = storageDirectory
        } else if RuntimeEnvironment.isRunningUnderXCTest {
            // Safety net: a test that forgets to pass a storage directory must never touch the user's real history.
            self.storageDirectory = fileManager.temporaryDirectory
                .appendingPathComponent("TranslatZ-xctest-\(ProcessInfo.processInfo.processIdentifier)/ClipboardHistory", isDirectory: true)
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

    func suspendIOQueueForTesting() {
        pendingLock.lock()
        defer { pendingLock.unlock() }
        guard !isQueueSuspended else { return }
        ioQueue.suspend()
        isQueueSuspended = true
    }

    func resumeIOQueueForTesting() {
        pendingLock.lock()
        defer { pendingLock.unlock() }
        guard isQueueSuspended else { return }
        ioQueue.resume()
        isQueueSuspended = false
    }

    deinit {
        pendingLock.lock()
        if isQueueSuspended {
            ioQueue.resume()
            isQueueSuspended = false
        }
        pendingLock.unlock()
    }

    func createDirectories() -> ClipboardHistoryPersistenceIssue? {
        do {
            try fileManager.createDirectory(at: imageDirectory, withIntermediateDirectories: true)
            setPermissions(0o700, atPath: storageDirectory.path)
            setPermissions(0o700, atPath: imageDirectory.path)
            do {
                var resourceValues = URLResourceValues()
                resourceValues.isExcludedFromBackup = true
                var url = storageDirectory
                try url.setResourceValues(resourceValues)
            } catch {
                os_log(
                    .error,
                    log: clipboardLog,
                    "Failed to set excluded-from-backup on %{public}@: %{public}@",
                    storageDirectory.path,
                    error.localizedDescription
                )
            }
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
        let fm = fileManager
        ioQueue.async { [weak self] in
            guard let self else { return }
            do {
                try encodedData.write(to: manifestURL, options: .atomic)
                setPermissions(0o600, atPath: manifestURL.path)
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
        if let image = NSImage(contentsOf: imageURL(for: fileName)) {
            return image
        }
        pendingLock.lock()
        defer { pendingLock.unlock() }
        if let data = pendingImageData[fileName] {
            return NSImage(data: data)
        }
        return nil
    }

    func thumbnail(for fileName: String, maxPixelSize: CGFloat) -> NSImage? {
        if let thumb = ClipboardImageThumbnailLoader.thumbnail(
            at: imageURL(for: fileName),
            maxPixelSize: maxPixelSize
        ) {
            return thumb
        }
        pendingLock.lock()
        defer { pendingLock.unlock() }
        if let data = pendingImageData[fileName],
           let image = NSImage(data: data)
        {
            return image
        }
        return nil
    }

    func loadThumbnailAsync(fileName: String, maxPixelSize: CGFloat, completion: @escaping @Sendable (NSImage?) -> Void) {
        let url = imageURL(for: fileName)
        ioQueue.async {
            let image = ClipboardImageThumbnailLoader.thumbnail(
                at: url,
                maxPixelSize: maxPixelSize
            )
            completion(image)
        }
    }

    func imageData(for fileName: String) -> Data? {
        if let data = try? Data(contentsOf: imageURL(for: fileName)) {
            return data
        }
        pendingLock.lock()
        defer { pendingLock.unlock() }
        return pendingImageData[fileName]
    }

    func writeImageData(_ data: Data, fileName: String) throws {
        _ = createDirectories()
        let url = imageURL(for: fileName)
        try data.write(to: url, options: .atomic)
        setPermissions(0o600, atPath: url.path)
    }

    func writeImageDataAsync(
        _ data: Data,
        fileName: String,
        completion: (@MainActor @Sendable (ClipboardHistoryPersistenceIssue?) -> Void)? = nil
    ) {
        pendingLock.lock()
        pendingImageData[fileName] = data
        pendingLock.unlock()

        let url = imageURL(for: fileName)
        let fm = fileManager
        ioQueue.async { [weak self] in
            guard let self else { return }
            if let dirIssue = createDirectories() {
                pendingLock.lock()
                pendingImageData.removeValue(forKey: fileName)
                pendingLock.unlock()
                Task { @MainActor in
                    completion?(dirIssue)
                }
                return
            }

            do {
                if simulateImageWriteFailure {
                    throw CocoaError(.fileWriteNoPermission)
                }
                try data.write(to: url, options: .atomic)
                setPermissions(0o600, atPath: url.path)
                pendingLock.lock()
                pendingImageData.removeValue(forKey: fileName)
                pendingLock.unlock()
                Task { @MainActor in
                    completion?(nil)
                }
            } catch {
                pendingLock.lock()
                pendingImageData.removeValue(forKey: fileName)
                pendingLock.unlock()
                Task { @MainActor in
                    completion?(.storageDirectoryUnavailable(error.localizedDescription))
                }
            }
        }
    }

    func imageExists(fileName: String) -> Bool {
        if fileManager.fileExists(atPath: imageURL(for: fileName).path) {
            return true
        }
        pendingLock.lock()
        defer { pendingLock.unlock() }
        return pendingImageData[fileName] != nil
    }

    func removeImageFile(fileName: String) -> ClipboardHistoryPersistenceIssue? {
        let url = imageURL(for: fileName)
        guard fileManager.fileExists(atPath: url.path) else {
            return nil
        }
        do {
            try fileManager.removeItem(at: url)
            return nil
        } catch {
            let nsError = error as NSError
            if nsError.domain == NSCocoaErrorDomain, nsError.code == NSFileNoSuchFileError {
                return nil
            }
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
        let fm = fileManager
        ioQueue.async {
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
        let manifestURL = manifestURL
        ioQueue.async { [weak self] in
            guard let self, let data = try? Data(contentsOf: manifestURL) else { return }
            do {
                try data.write(to: backupURL, options: .atomic)
                setPermissions(0o600, atPath: backupURL.path)
            } catch {
                os_log(
                    .error,
                    log: clipboardLog,
                    "Failed to write corrupt manifest backup to %{public}@: %{public}@",
                    backupURL.path,
                    error.localizedDescription
                )
            }
        }
    }

    private func setPermissions(_ permissions: Int, atPath path: String) {
        do {
            try fileManager.setAttributes([.posixPermissions: permissions], ofItemAtPath: path)
        } catch {
            os_log(
                .error,
                log: clipboardLog,
                "Failed to set permissions %o on %{public}@: %{public}@",
                permissions,
                path,
                error.localizedDescription
            )
        }
    }
}
