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
            let appSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            self.storageDirectory = appSupport.appendingPathComponent("TranslatZ/OfflineModels", isDirectory: true)
        }
        self.defaults = defaults
    }

    // MARK: - Run

    /// Call once from `applicationDidFinishLaunching`. No-ops after the first successful run.
    public func runIfNeeded() {
        guard !defaults.bool(forKey: Self.defaultsKey) else { return }
        run()
        defaults.set(true, forKey: Self.defaultsKey)
    }

    /// Performs the cleanup. Returns the names of files actually removed (useful for tests/logging).
    @discardableResult
    public func run() -> [String] {
        var removed: [String] = []
        for name in Self.legacyFileNames {
            let url = storageDirectory.appendingPathComponent(name)
            guard fileManager.fileExists(atPath: url.path) else { continue }
            do {
                try fileManager.removeItem(at: url)
                removed.append(name)
                os_log(.info, "OfflineModelCleaner: removed legacy file %{public}@", name)
            } catch {
                os_log(.error, "OfflineModelCleaner: failed to remove %{public}@: %{public}@", name, error.localizedDescription)
            }
        }
        return removed
    }
}
