import Combine
import Compression
import CryptoKit
import Foundation

// Mirrors gesture shared/offline-store.js + background/offline-translation.js
// Uses FileManager instead of IndexedDB, URLSession instead of fetch, CryptoKit for SHA256.
// Fixed: robust gzip handling without Process deadlock, proper MainActor offloading, resumable download.

@MainActor
public final class OfflineTranslationStore: ObservableObject {
    public static let shared = OfflineTranslationStore()

    private let defaults: UserDefaults
    private let fileManager: FileManager
    private let urlSession: URLSession
    private let stateKey = "offlineTranslationState"
    private let enabledKey = "offlineTranslationEnabled"

    @Published public private(set) var status: OfflineStatus = .initial
    @Published public var isEnabled: Bool {
        didSet { defaults.set(isEnabled, forKey: enabledKey) }
    }

    private var downloadTask: Task<Void, Never>?
    private var readyCache: Bool?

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
            status = OfflineStatus(state: .idle, step: 0, totalSteps: OfflineDownloadPlan.totalSteps, label: "", error: "", installed: false, host: Self.currentHost)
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

    private func cleanupPartials() {
        for key in OfflineDownloadPlan.requiredKeys {
            let url = fileURL(for: key)
            if let attrs = try? fileManager.attributesOfItem(atPath: url.path),
               let size = attrs[.size] as? UInt64, size == 0
            {
                try? fileManager.removeItem(at: url)
            }
        }
    }

    private func fileURL(for key: String) -> URL {
        let safe = key.replacingOccurrences(of: ":", with: "_")
        return storageDirectory.appendingPathComponent(safe)
    }

    private func isFileValid(_ key: String) -> Bool {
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

    public func getStatus() async -> OfflineStatus {
        let installed = await isReady()
        var s = status
        if s.state == .idle, installed {
            s.state = .ready
        }
        s.installed = installed
        s.host = Self.currentHost
        s.totalSteps = OfflineDownloadPlan.totalSteps
        return s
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

    private func persist(_ s: OfflineStatus) {
        let stored = StoredState(from: s)
        if let data = try? JSONEncoder().encode(stored) {
            defaults.set(data, forKey: stateKey)
        }
    }

    private func setStatus(_ patch: (inout OfflineStatus) -> Void) {
        var s = status
        patch(&s)
        status = s
        persist(s)
    }

    // MARK: - Download

    public func startDownload() {
        guard downloadTask == nil else { return }
        // Prevent starting if already ready
        if status.state == .downloading {
            return
        }
        downloadTask = Task { [weak self] in
            guard let self else { return }
            await performDownload()
        }
    }

    public func cancelDownload() {
        downloadTask?.cancel()
        downloadTask = nil
        setStatus { $0.state = .idle; $0.label = ""; $0.error = "" }
    }

    private func performDownload() async {
        setStatus { $0.state = .downloading; $0.step = 0; $0.totalSteps = OfflineDownloadPlan.totalSteps; $0.label = ""; $0.error = "" }
        readyCache = nil

        for (index, item) in OfflineDownloadPlan.items.enumerated() {
            if Task.isCancelled {
                setStatus { $0.state = .idle; $0.label = ""; $0.error = "" }
                downloadTask = nil
                return
            }
            // Resume: skip only if valid (size>0). Corrupt 0-byte files already cleaned.
            if isFileValid(item.key) {
                setStatus { $0.step = index + 1 }
                continue
            }
            // Remove any stale partial before retry
            try? fileManager.removeItem(at: fileURL(for: item.key))
            setStatus { $0.step = index; $0.label = String(localized: "offline.downloading \(item.label)") }

            do {
                // Build request with proper headers (GitHub needs User-Agent)
                var request = URLRequest(url: item.url, timeoutInterval: 180)
                request.setValue("TranslatZ/1.1 (offline-model)", forHTTPHeaderField: "User-Agent")
                request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
                let (data, response) = try await urlSession.data(for: request)
                guard let http = response as? HTTPURLResponse, (200 ... 299).contains(http.statusCode) else {
                    let code = (response as? HTTPURLResponse)?.statusCode ?? -1
                    throw OfflineTranslationError.downloadFailed("HTTP \(code) — \(item.url.lastPathComponent)")
                }
                // Heavy work off MainActor: gunzip + sha + write
                let buffer: Data = try await Task.detached(priority: .userInitiated) {
                    var buf = data
                    if item.gz {
                        buf = try Self.gunzip(data: data)
                    }
                    return buf
                }.value

                if let expected = item.sha256 {
                    let actual = sha256Hex(buffer)
                    guard actual.lowercased() == expected.lowercased() else {
                        throw OfflineTranslationError.checksumMismatch(item.label)
                    }
                }
                let url = fileURL(for: item.key)
                // Ensure directory exists
                try fileManager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                // Atomic write
                try buffer.write(to: url, options: .atomic)
                setStatus { $0.step = index + 1 }
            } catch is CancellationError {
                setStatus { $0.state = .idle; $0.label = ""; $0.error = "" }
                downloadTask = nil
                return
            } catch {
                // Clean partial on failure
                try? fileManager.removeItem(at: fileURL(for: item.key))
                let msg: String = if let offlineErr = error as? OfflineTranslationError {
                    offlineErr.localizedDescription
                } else {
                    error.localizedDescription
                }
                setStatus { $0.state = .error; $0.error = msg }
                downloadTask = nil
                return
            }
        }
        readyCache = nil
        let installed = await isReady()
        setStatus {
            $0.state = installed ? .ready : .idle
            $0.step = OfflineDownloadPlan.totalSteps
            $0.label = installed ? String(localized: "offline.ready") : ""
            $0.error = ""
            $0.installed = installed
        }
        downloadTask = nil
    }

    public func removeModel() async {
        downloadTask?.cancel()
        downloadTask = nil
        for key in OfflineDownloadPlan.requiredKeys {
            try? fileManager.removeItem(at: fileURL(for: key))
        }
        // Also remove glue/wasm if they were counted (already in requiredKeys)
        readyCache = nil
        cleanupPartials()
        setStatus { $0.state = .idle; $0.step = 0; $0.label = ""; $0.error = ""; $0.installed = false }
    }

    // MARK: - Crypto & Gzip

    func sha256Hex(_ data: Data) -> String {
        let digest = SHA256.hash(data: data)
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    // MARK: - Stored state

    private struct StoredState: Codable {
        var stateRaw: String
        var step: Int
        var totalSteps: Int
        var label: String
        var error: String
        func toStatus() -> OfflineStatus {
            OfflineStatus(state: OfflineTranslationState(rawValue: stateRaw) ?? .idle, step: step, totalSteps: totalSteps, label: label, error: error, installed: false, host: OfflineTranslationStore.currentHost)
        }

        init(from s: OfflineStatus) {
            stateRaw = s.state.rawValue; step = s.step; totalSteps = s.totalSteps; label = s.label; error = s.error
        }
    }
}

extension OfflineTranslationStore {
    // MARK: - Gzip (file-based gunzip: reliable for 390KB vocab and 24MB model, no pipe deadlock)

    nonisolated static func gunzip(data: Data) throws -> Data {
        guard data.count >= 2, data[0] == 0x1F, data[1] == 0x8B else { return data }
        // Use file-based gunzip for all gzip — handles any size correctly via /usr/bin/gunzip
        // Fallback to Compression for sandbox where gunzip binary unavailable
        do {
            return try decompressViaFile(data)
        } catch {
            // Try Compression as fallback (for sandbox)
            if let fallback = try? decompressViaCompressionStripped(data) {
                return fallback
            }
            throw error
        }
    }

    private nonisolated static func decompressViaFile(_ data: Data) throws -> Data {
        let fm = FileManager.default
        let tmpDir = fm.temporaryDirectory
        let inURL = tmpDir.appendingPathComponent("translatz-\(UUID().uuidString).gz")
        let outURL = tmpDir.appendingPathComponent("translatz-\(UUID().uuidString).bin")
        defer {
            try? fm.removeItem(at: inURL)
            try? fm.removeItem(at: outURL)
        }
        try data.write(to: inURL, options: .atomic)
        fm.createFile(atPath: outURL.path, contents: nil)
        guard let outHandle = FileHandle(forWritingAtPath: outURL.path) else {
            throw OfflineTranslationError.downloadFailed("gunzip: cannot create output file")
        }
        defer { try? outHandle.close() }
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/gunzip")
        proc.arguments = ["-c", inURL.path]
        proc.standardOutput = outHandle
        let errPipe = Pipe()
        proc.standardError = errPipe
        try proc.run()
        proc.waitUntilExit()
        try outHandle.close()
        guard proc.terminationStatus == 0 else {
            let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
            let errStr = String(data: errData, encoding: .utf8) ?? "unknown"
            // Fallback to Compression if gunzip binary failed (sandbox)
            if let fallback = try? decompressViaCompressionStripped(data) {
                return fallback
            }
            throw OfflineTranslationError.downloadFailed("Gunzip failed (\(proc.terminationStatus)): \(errStr)")
        }
        let outData = try Data(contentsOf: outURL)
        guard !outData.isEmpty else {
            throw OfflineTranslationError.downloadFailed("Gunzip produced empty")
        }
        return outData
    }

    private nonisolated static func decompressViaCompressionStripped(_ data: Data) throws -> Data {
        var offset = 10
        guard data.count > 10 else { throw OfflineTranslationError.downloadFailed("Invalid gzip header") }
        let flg = data[3]
        if flg & 0x04 != 0 {
            guard data.count > offset + 2 else { throw OfflineTranslationError.downloadFailed("Invalid gzip FEXTRA") }
            let xlen = Int(data[offset]) | (Int(data[offset + 1]) << 8)
            offset += 2 + xlen
        }
        if flg & 0x08 != 0 {
            while offset < data.count, data[offset] != 0 {
                offset += 1
            }
            offset += 1
        }
        if flg & 0x10 != 0 {
            while offset < data.count, data[offset] != 0 {
                offset += 1
            }
            offset += 1
        }
        if flg & 0x02 != 0 {
            offset += 2
        }
        guard offset + 8 <= data.count else { throw OfflineTranslationError.downloadFailed("Invalid gzip trailer") }
        let payload = data[offset ..< (data.count - 8)]
        return try decompressViaCompression(Data(payload))
    }

    private nonisolated static func decompressViaCompression(_ data: Data) throws -> Data {
        let dstChunk = 64 * 1024
        let dstBuffer = UnsafeMutablePointer<UInt8>.allocate(capacity: dstChunk)
        defer { dstBuffer.deallocate() }
        var output = Data()
        try data.withUnsafeBytes { (srcRaw: UnsafeRawBufferPointer) in
            guard let srcBase = srcRaw.baseAddress?.assumingMemoryBound(to: UInt8.self) else {
                throw OfflineTranslationError.downloadFailed("Invalid src buffer")
            }
            var stream = compression_stream(dst_ptr: dstBuffer, dst_size: dstChunk, src_ptr: srcBase, src_size: data.count, state: nil)
            var status = compression_stream_init(&stream, COMPRESSION_STREAM_DECODE, COMPRESSION_ZLIB)
            guard status != COMPRESSION_STATUS_ERROR else {
                throw OfflineTranslationError.downloadFailed("compression_stream_init failed")
            }
            defer { compression_stream_destroy(&stream) }
            repeat {
                stream.dst_ptr = dstBuffer
                stream.dst_size = dstChunk
                let flags: Int32 = stream.src_size == 0 ? Int32(COMPRESSION_STREAM_FINALIZE.rawValue) : 0
                status = compression_stream_process(&stream, flags)
                switch status {
                case COMPRESSION_STATUS_OK, COMPRESSION_STATUS_END:
                    let produced = dstChunk - stream.dst_size
                    if produced > 0 {
                        output.append(dstBuffer, count: produced)
                    }
                    if status == COMPRESSION_STATUS_END {
                        break
                    }
                case COMPRESSION_STATUS_ERROR:
                    throw OfflineTranslationError.downloadFailed("compression_stream_process error")
                default: break
                }
            } while status == COMPRESSION_STATUS_OK
        }
        guard !output.isEmpty else { throw OfflineTranslationError.downloadFailed("Decompressed empty") }
        return output
    }
}
