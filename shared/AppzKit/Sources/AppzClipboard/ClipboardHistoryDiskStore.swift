import AppKit
import Foundation
import os.log

public let clipboardLog = OSLog(
    subsystem: Bundle.main.bundleIdentifier ?? "com.best.translatz",
    category: "clipboard"
)

public enum ClipboardHistoryManifestLoadResult {
    case missing
    case loaded([ClipboardHistoryItem])
    case partiallyLoaded([ClipboardHistoryItem], skippedCount: Int)
    case unreadable(String)
    case corrupt(String)
}

public final class ClipboardHistoryDiskStore: @unchecked Sendable {
    public let storageDirectory: URL
    public let imageDirectory: URL
    public let manifestURL: URL
    public let fileManager: FileManager
    let ioQueue = DispatchQueue(label: "com.appz.clipboardhistory.io", qos: .utility)
    let pendingLock = NSLock()
    var pendingImageData: [String: Data] = [:]
    var pendingOrphanCleanupNames: Set<String>?
    var isOrphanCleanupScheduled = false
    var isQueueSuspended = false
    var pendingDeleteFileNames: Set<String> = []
    var didCreateDirectories = false
    let ioQueueSpecificKey = DispatchSpecificKey<Void>()
    // swiftlint:disable:next identifier_name
    var _simulateImageWriteFailure = false

    public init(storageDirectory: URL? = nil, fileManager: FileManager = .default) {
        self.fileManager = fileManager

        if let storageDirectory {
            self.storageDirectory = storageDirectory
        } else if ClipboardEnvironment.isRunningUnderXCTest {
            // Safety net: a test that forgets to pass a storage directory must never touch the user's real history.
            self.storageDirectory = fileManager.temporaryDirectory
                .appendingPathComponent("AppzClipboard-xctest-\(ProcessInfo.processInfo.processIdentifier)/ClipboardHistory", isDirectory: true)
        } else {
            let baseURL = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? fileManager.temporaryDirectory
            // Giữ nguyên thư mục cũ của Translat-Z để lịch sử clipboard đã lưu không bị mất khi tách module.
            self.storageDirectory = baseURL.appendingPathComponent("TranslatZ/ClipboardHistory", isDirectory: true)
        }

        imageDirectory = self.storageDirectory.appendingPathComponent("Images", isDirectory: true)
        manifestURL = self.storageDirectory.appendingPathComponent("manifest.json")
        ioQueue.setSpecific(key: ioQueueSpecificKey, value: ())
    }

    deinit {
        pendingLock.lock()
        if isQueueSuspended {
            ioQueue.resume()
            isQueueSuspended = false
        }
        pendingLock.unlock()
    }

    public func createDirectories() -> ClipboardHistoryPersistenceIssue? {
        pendingLock.lock()
        let alreadyCreated = didCreateDirectories && fileManager.fileExists(atPath: imageDirectory.path)
        pendingLock.unlock()
        if alreadyCreated { return nil }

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
            pendingLock.lock()
            didCreateDirectories = true
            pendingLock.unlock()
            return nil
        } catch {
            return .storageDirectoryUnavailable(error.localizedDescription)
        }
    }

    public func loadManifest() -> ClipboardHistoryManifestLoadResult {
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
            // Lossy fallback: keep every individually-decodable item instead of dropping the whole history.
            if let decoded = decodeLossily(data) {
                return decoded
            }
            backupCorruptManifest()
            return .corrupt(error.localizedDescription)
        }
    }

    public func writeManifest(
        items: [ClipboardHistoryItem],
        completion: (@MainActor @Sendable (ClipboardHistoryPersistenceIssue?) -> Void)? = nil
    ) -> ClipboardHistoryPersistenceIssue? {
        if let directoryIssue = createDirectories() {
            return directoryIssue
        }

        let manifestURL = manifestURL
        let fm = fileManager
        ioQueue.async { [weak self] in
            guard let self else { return }
            let encodedData: Data
            do {
                encodedData = try JSONEncoder.clipboardHistory.encode(items)
            } catch {
                Task { @MainActor in
                    completion?(.manifestWriteFailed(error.localizedDescription))
                }
                return
            }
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

    private func decodeLossily(_ data: Data) -> ClipboardHistoryManifestLoadResult? {
        guard let parsed = try? JSONSerialization.jsonObject(with: data),
              let elements = parsed as? [Any]
        else { return nil }

        let decoder = JSONDecoder.clipboardHistory
        var items: [ClipboardHistoryItem] = []
        var skippedCount = 0
        for element in elements {
            if let elementData = try? JSONSerialization.data(withJSONObject: element),
               let item = try? decoder.decode(ClipboardHistoryItem.self, from: elementData)
            {
                items.append(item)
            } else {
                skippedCount += 1
            }
        }
        guard skippedCount > 0, !items.isEmpty else { return nil }
        backupCorruptManifest()
        return .partiallyLoaded(items, skippedCount: skippedCount)
    }

    func displayName(atPath path: String) -> String {
        fileManager.displayName(atPath: path)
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

    func setPermissions(_ permissions: Int, atPath path: String) {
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
