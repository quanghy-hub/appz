import Foundation

/// Result of one folder scan (the async `fd` path is the only scanner).
struct FolderScanResult {
    var entries: [FolderEntry]
    var truncated: Bool
    var unreadableRoots: [URL]
    /// Set when the scan did not complete (timeout, crash, cancellation); the UI shows it.
    var failure: FolderScanFailure?
}

/// Why an fd scan did not deliver a complete result.
///
/// Only `nil` from `FdIndexer.scanAsync` means "fd is not available": every other problem
/// (timeout, crash, cancellation) is reported through this value so callers never silently
/// fall back to a slow in-process walk.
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
        case let .launchFailed(reason):
            reason.isEmpty
                ? "Không chạy được fd — kết quả có thể chưa đầy đủ."
                : "Không chạy được fd (\(reason)) — kết quả có thể chưa đầy đủ."
        }
    }
}

/// Raw output of one fd invocation: records still carry fd's trailing "/" for directories.
/// `diagnostics` is log-only transport; it is never stored on `FolderScanResult`.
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
