import Combine
import Foundation

// Mirrors gesture shared/offline-store.js + background/offline-translation.js
// Uses FileManager instead of IndexedDB, URLSession instead of fetch, CryptoKit for SHA256.
// Fixed: robust gzip handling without Process deadlock, proper MainActor offloading, resumable download.

@MainActor
public final class OfflineTranslationStore: ObservableObject {
    public static let shared = OfflineTranslationStore()

    private let defaults: UserDefaults
    let fileManager: FileManager
    let urlSession: URLSession
    private let stateKey = "offlineTranslationState"
    private let enabledKey = "offlineTranslationEnabled"

    @Published public private(set) var status: OfflineStatus = .initial
    @Published public var isEnabled: Bool {
        didSet { defaults.set(isEnabled, forKey: enabledKey) }
    }

    var downloadTask: Task<Void, Never>?
    var readyCache: Bool?

    public let storageDirectory: URL

    public init(
        defaults: UserDefaults = .standard,
        fileManager: FileManager = .default,
        urlSession: URLSession? = nil,
        storageDirectory: URL? = nil
    ) {
        self.defaults = defaults
        self.fileManager = fileManager
        if let urlSession {
            self.urlSession = urlSession
        } else {
            let config = URLSessionConfiguration.default
            config.timeoutIntervalForRequest = 180
            config.timeoutIntervalForResource = 300
            config.waitsForConnectivity = true
            config.requestCachePolicy = .reloadIgnoringLocalCacheData
            self.urlSession = URLSession(configuration: config)
        }
        if let storageDirectory {
            self.storageDirectory = storageDirectory
        } else {
            let appSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            self.storageDirectory = appSupport.appendingPathComponent("TranslatZ/OfflineModels", isDirectory: true)
        }
        let enabled = defaults.object(forKey: enabledKey) as? Bool ?? false
        isEnabled = enabled
        if let data = defaults.data(forKey: stateKey),
           let decoded = try? JSONDecoder().decode(StoredState.self, from: data)
        {
            var s = decoded.toStatus()
            if s.state == .downloading {
                s.state = .idle
                s.label = ""
                s.error = ""
            }
            status = s
        } else {
            status = OfflineStatus(
                state: .idle,
                step: 0,
                totalSteps: OfflineDownloadPlan.totalSteps,
                label: "",
                error: "",
                installed: false,
                host: Self.currentHost
            )
        }
        createDirectoriesIfNeeded()
        // Clean up any zero-byte / corrupt partials from previous crash
        cleanupPartials()
        Task { await refreshInstalled() }
    }

    // MARK: - Helpers

    private nonisolated static var currentHost: String {
        if #available(macOS 15, *) {
            return "apple"
        }
        return "fallback"
    }

    private func createDirectoriesIfNeeded() {
        try? fileManager.createDirectory(at: storageDirectory, withIntermediateDirectories: true)
    }

    func cleanupPartials() {
        for key in OfflineDownloadPlan.requiredKeys {
            let url = fileURL(for: key)
            if let attrs = try? fileManager.attributesOfItem(atPath: url.path),
               let size = attrs[.size] as? UInt64, size == 0
            {
                try? fileManager.removeItem(at: url)
            }
        }
    }

    func fileURL(for key: String) -> URL {
        let safe = key.replacingOccurrences(of: ":", with: "_")
        return storageDirectory.appendingPathComponent(safe)
    }

    func isFileValid(_ key: String) -> Bool {
        let url = fileURL(for: key)
        guard fileManager.fileExists(atPath: url.path) else { return false }
        // Consider valid if file exists and size >0; 0-byte partials are cleaned in cleanupPartials()
        if let attrs = try? fileManager.attributesOfItem(atPath: url.path),
           let size = attrs[.size] as? UInt64, size == 0
        {
            return false
        }
        return true
    }

    public func isPairSupported(source: Language, target: Language) -> Bool {
        source == .english && target == .vietnamese
    }

    public func isReady() async -> Bool {
        if let cached = readyCache {
            return cached
        }
        let allExist = OfflineDownloadPlan.requiredKeys.allSatisfy { isFileValid($0) }
        readyCache = allExist
        return allExist
    }

    @discardableResult
    public func refreshInstalled() async -> OfflineStatus {
        let installed = await isReady()
        var s = status
        s.installed = installed
        if s.state == .idle, installed {
            s.state = .ready
        }
        status = s
        persist(s)
        return s
    }

    // MARK: - State Persistence

    func persist(_ s: OfflineStatus) {
        let stored = StoredState(from: s)
        if let data = try? JSONEncoder().encode(stored) {
            defaults.set(data, forKey: stateKey)
        }
    }

    func setStatus(_ patch: (inout OfflineStatus) -> Void) {
        var s = status
        patch(&s)
        status = s
        persist(s)
    }

    // MARK: - Stored state

    struct StoredState: Codable {
        var stateRaw: String
        var step: Int
        var totalSteps: Int
        var label: String
        var error: String
        func toStatus() -> OfflineStatus {
            OfflineStatus(
                state: OfflineTranslationState(rawValue: stateRaw) ?? .idle,
                step: step,
                totalSteps: totalSteps,
                label: label,
                error: error,
                installed: false,
                host: OfflineTranslationStore.currentHost
            )
        }

        init(from s: OfflineStatus) {
            stateRaw = s.state.rawValue; step = s.step; totalSteps = s.totalSteps; label = s.label; error = s.error
        }
    }
}
