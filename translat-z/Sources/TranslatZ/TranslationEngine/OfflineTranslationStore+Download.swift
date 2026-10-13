import Foundation

@MainActor
extension OfflineTranslationStore {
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

    func performDownload() async {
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
}
