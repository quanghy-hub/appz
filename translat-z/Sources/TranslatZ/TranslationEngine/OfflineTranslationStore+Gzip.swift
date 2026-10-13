import Compression
import CryptoKit
import Foundation

extension OfflineTranslationStore {
    // MARK: - Crypto & Gzip

    func sha256Hex(_ data: Data) -> String {
        let digest = SHA256.hash(data: data)
        return digest.map { String(format: "%02x", $0) }.joined()
    }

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
