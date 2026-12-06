import Foundation

/// Why an fd scan did not deliver a complete result.
///
/// Only `nil` from `FdIndexer.scanAsync` means "fd is not available": every other problem
/// (timeout, crash, cancellation) is reported through this value so callers never silently
/// fall back to the slow in-process walk.
enum FolderScanFailure: Equatable, Sendable {
    case timedOut
    case cancelled
    case failed(status: Int32)
    case launchFailed(String)

    /// Short text the UI can display next to the result list.
    var userMessage: String {
        switch self {
        case .timedOut:
            "Quét thư mục quá lâu — kết quả có thể chưa đầy đủ."
        case .cancelled:
            "Đã huỷ quét thư mục."
        case let .failed(status):
            "fd lỗi (mã \(status)) — kết quả có thể chưa đầy đủ."
        case .launchFailed:
            "Không chạy được fd — kết quả có thể chưa đầy đủ."
        }
    }
}

enum FdError: Error, LocalizedError {
    case processFailed(status: Int32)
    case timedOut
    case cancelled

    var errorDescription: String? {
        switch self {
        case let .processFailed(status):
            "fd process failed with exit code \(status)"
        case .timedOut:
            "fd process timed out"
        case .cancelled:
            "fd process was cancelled"
        }
    }
}

/// Raw output of one fd invocation: records still carry fd's trailing "/" for directories.
struct FdRunOutput: Sendable {
    var records: [String] = []
    var truncated: Bool = false
    var failure: FolderScanFailure?
    var diagnostics: String?
}

/// Thread-safe, size-capped text collector for stderr diagnostics.
final class BoundedDiagnostics: @unchecked Sendable {
    private let lock = NSLock()
    private var text = ""
    private let limit: Int

    init(limit: Int) {
        self.limit = limit
    }

    func append(_ data: Data) {
        lock.lock()
        defer { lock.unlock() }
        guard text.utf8.count < limit else { return }
        text += String(bytes: data, encoding: .utf8) ?? ""
        if text.utf8.count > limit {
            text = String(text.prefix(limit))
        }
    }

    var value: String {
        lock.lock()
        defer { lock.unlock() }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
