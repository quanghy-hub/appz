import Foundation

enum FdError: Error, LocalizedError {
    case processFailed(status: Int32)
    case timedOut

    var errorDescription: String? {
        switch self {
        case let .processFailed(status):
            "fd process failed with exit code \(status)"
        case .timedOut:
            "fd process timed out"
        }
    }
}

enum FdIndexer {
    private static let packageGlobs: [String] = [
        "*.app",
        "*.bundle",
        "*.framework",
        "*.xcodeproj",
        "*.xcworkspace",
        "*.photoslibrary"
    ]

    static func executableURL(
        candidates: [URL]? = nil,
        fileManager: FileManager = .default
    ) -> URL? {
        let list: [URL]
        if let candidates {
            list = candidates
        } else {
            var defaults: [URL] = []
            if let aux = Bundle.main.url(forAuxiliaryExecutable: "fd") {
                defaults.append(aux)
            }
            defaults.append(URL(fileURLWithPath: "/opt/homebrew/bin/fd"))
            defaults.append(URL(fileURLWithPath: "/usr/local/bin/fd"))
            list = defaults
        }
        return list.first { fileManager.isExecutableFile(atPath: $0.path) }
    }

    static func arguments(
        roots: [URL],
        maxDepth: Int,
        maxResults: Int,
        excludedNames: Set<String>
    ) -> [String] {
        var args: [String] = [
            "--no-ignore",
            "--absolute-path",
            "--color", "never",
            "--print0",
            "--max-depth", String(maxDepth),
            "--max-results", String(maxResults),
            "--type", "f",
            "--type", "d"
        ]
        for name in excludedNames.sorted() {
            args.append("--exclude")
            args.append(name)
        }
        for glob in packageGlobs {
            args.append("--exclude")
            args.append(glob)
        }
        args.append(".")
        for root in roots {
            args.append(root.path)
        }
        return args
    }

    static func parse(
        _ output: Data,
        roots: [URL],
        maxEntries: Int,
        fileManager: FileManager = .default
    ) -> FolderScanResult {
        var seen: Set<String> = []
        var entries: [FolderEntry] = []
        var unreadableRoots: [URL] = []

        for root in roots {
            var isDir: ObjCBool = false
            guard fileManager.fileExists(atPath: root.path, isDirectory: &isDir),
                  isDir.boolValue
            else {
                continue
            }
            guard fileManager.isReadableFile(atPath: root.path) else {
                unreadableRoots.append(root)
                continue
            }
            let std = root.standardized.path
            if seen.insert(std).inserted {
                entries.append(FolderEntry(name: root.lastPathComponent, url: root, isDirectory: true))
            }
            if root.path != std {
                seen.insert(root.path)
            }
        }

        let chunks = output.split(separator: 0)
        let truncated = chunks.count >= maxEntries

        for chunk in chunks where !chunk.isEmpty {
            guard let str = String(bytes: chunk, encoding: .utf8) else { continue }
            let isDir = str.hasSuffix("/")
            let clean = (isDir && str != "/") ? String(str.dropLast()) : str
            guard !clean.isEmpty else { continue }
            if seen.insert(clean).inserted {
                let url = URL(fileURLWithPath: clean, isDirectory: isDir)
                entries.append(FolderEntry(name: url.lastPathComponent, url: url, isDirectory: isDir))
            }
        }

        entries.sort {
            if $0.normalizedName != $1.normalizedName {
                return $0.normalizedName < $1.normalizedName
            }
            return $0.url.path < $1.url.path
        }

        return FolderScanResult(entries: entries, truncated: truncated, unreadableRoots: unreadableRoots)
    }

    static func runProcess(executable: URL, arguments: [String]) throws -> Data {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments

        let stdoutPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = FileHandle.nullDevice

        let workItem = DispatchWorkItem { [weak process] in
            if let process, process.isRunning {
                process.terminate()
            }
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + 10.0, execute: workItem)
        defer {
            workItem.cancel()
        }

        try process.run()

        let data = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        guard process.terminationReason == .exit, process.terminationStatus == 0 else {
            throw FdError.processFailed(status: process.terminationStatus)
        }

        return data
    }

    static func scan(
        roots: [URL],
        maxDepth: Int = 7,
        maxEntries: Int = 100_000,
        excludedNames: Set<String> = FolderIndexer.defaultExcludedNames,
        executable: URL? = FdIndexer.executableURL(),
        run: (@Sendable (URL, [String]) throws -> Data) = FdIndexer.runProcess
    ) -> FolderScanResult? {
        guard let executable else { return nil }
        guard !roots.isEmpty else {
            return FolderScanResult(entries: [], truncated: false, unreadableRoots: [])
        }
        let args = arguments(
            roots: roots,
            maxDepth: maxDepth,
            maxResults: maxEntries,
            excludedNames: excludedNames
        )
        do {
            let output = try run(executable, args)
            return parse(output, roots: roots, maxEntries: maxEntries)
        } catch {
            return nil
        }
    }
}
