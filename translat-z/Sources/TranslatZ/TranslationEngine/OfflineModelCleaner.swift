import Foundation
import os.log

/// Removes leftover Bergamot/WASM files downloaded by the old offline pipeline.
/// Safe: only deletes files whose names are in the fixed `legacyFileNames` list,
/// only inside the `OfflineModels` directory, never recursively.
/// Runs once per install; guarded by a UserDefaults flag.
public struct OfflineModelCleaner {
    // Exact file names the old OfflineDownloadPlan would have written.
    // Keys were: engine.glue, engine.wasm, en-vi:model, en-vi:lex, en-vi:vocab
    // fileURL(for:) replaced ":" with "_", so the on-disk names are:
    static let legacyFileNames: [String] = [
        "engine.glue",
        "engine.wasm",
        "en-vi_model",
        "en-vi_lex",
        "en-vi_vocab"
    ]

    static let defaultsKey = "offlineModelCleanerDidRun"

    // MARK: - Dependencies (injected for testability)

    var fileManager: FileManager
    var storageDirectory: URL
    var defaults: UserDefaults

    // MARK: - Init

    public init(
        fileManager: FileManager = .default,
        storageDirectory: URL? = nil,
        defaults: UserDefaults = .standard
    ) {
        self.fileManager = fileManager
        if let storageDirectory {
            self.storageDirectory = storageDirectory
        } else {
            let appSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? fileManager.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
            self.storageDirectory = appSupport.appendingPathComponent("TranslatZ/OfflineModels", isDirectory: true)
        }
        self.defaults = defaults
    }

    // MARK: - Run

    /// Call once from `applicationDidFinishLaunching`. No-ops after the first successful run.
    /// The 'already ran' flag is set only when the run reports no failures, so a transient
    /// permission error will not suppress a future cleanup attempt.
    public func runIfNeeded() {
        guard !defaults.bool(forKey: Self.defaultsKey) else { return }
        let (_, failed) = runDetailed()
        if failed.isEmpty {
            defaults.set(true, forKey: Self.defaultsKey)
        }
    }

    /// Performs the cleanup. Returns the names of files actually removed (useful for tests/logging).
    @discardableResult
    public func run() -> [String] {
        runDetailed().removed
    }

    /// Performs the cleanup. Returns both removed and failed file names.
    public func runDetailed() -> (removed: [String], failed: [String]) {
        var removed: [String] = []
        var failed: [String] = []
        for name in Self.legacyFileNames {
            let url = storageDirectory.appendingPathComponent(name)
            guard fileManager.fileExists(atPath: url.path) else { continue }
            do {
                try fileManager.removeItem(at: url)
                removed.append(name)
                os_log(.info, "OfflineModelCleaner: removed legacy file %{public}@", name)
            } catch {
                failed.append(name)
                os_log(.error, "OfflineModelCleaner: failed to remove %{public}@: %{public}@", name, error.localizedDescription)
            }
        }
        return (removed, failed)
    }
}
