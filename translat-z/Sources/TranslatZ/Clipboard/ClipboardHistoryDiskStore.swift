import AppKit
import Foundation
import os.log

let clipboardLog = OSLog(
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
    let storageDirectory: URL
    let imageDirectory: URL
    let manifestURL: URL
    let fileManager: FileManager
    let ioQueue = DispatchQueue(label: "com.best.translatz.clipboardhistory.io", qos: .utility)
    let pendingLock = NSLock()
    var pendingImageData: [String: Data] = [:]
    var isQueueSuspended = false
    // swiftlint:disable:next identifier_name
    var _simulateImageWriteFailure = false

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
