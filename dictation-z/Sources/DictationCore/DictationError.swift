import Foundation

public enum DictationError: Error, LocalizedError, Equatable {
    case microphonePermissionDenied
    case speechPermissionDenied
    case missingAPIKey(EngineKind)
    case engineUnavailable(EngineKind)
    case emptyAudio
    case cancelled
    case http(status: Int, message: String)
    case decoding(String)
    case noEngineSucceeded([String])

    public var errorDescription: String? {
        switch self {
        case .microphonePermissionDenied: "Chưa có quyền micro"
        case .speechPermissionDenied: "Chưa có quyền nhận dạng giọng nói"
        case let .missingAPIKey(kind): "Thiếu API key cho \(kind.displayName)"
        case let .engineUnavailable(kind): "\(kind.displayName) không dùng được trên máy này"
        case .emptyAudio: "Không nghe thấy giọng nói"
        case .cancelled: "Đã huỷ"
        case let .http(status, message): Self.httpDescription(status: status, message: message)
        case let .decoding(message): "Không đọc được phản hồi: \(message)"
        case let .noEngineSucceeded(errors): "Không engine nào chạy được: \(errors.joined(separator: "; "))"
        }
    }

    /// Lỗi tạm thời thì thử engine kế tiếp; lỗi cấu hình thì báo luôn cho user.
    public var isRetryable: Bool {
        switch self {
        case let .http(status, _):
            // 429 (rate limit), 5xx (server) và 0 (transport) là tạm thời;
            // 400/401/403 là sai key/cấu hình nên phải báo ngay, không thử engine khác.
            status == 0 || status == 429 || (500 ..< 600).contains(status)
        case .emptyAudio, .engineUnavailable, .decoding: true
        case .microphonePermissionDenied, .speechPermissionDenied, .missingAPIKey, .cancelled, .noEngineSucceeded: false
        }
    }
}

/// Câu hiển thị cho lỗi HTTP. 429/5xx là lỗi tạm thời nên gợi ý thử lại hoặc đổi engine,
/// và không bao giờ lộ text tiếng Anh của URLSession ra overlay.
extension DictationError {
    public static func httpDescription(status: Int, message: String) -> String {
        switch status {
        case 429:
            "Engine đang quá tải (429). Thử lại sau vài giây hoặc đổi engine khác trong Settings."
        case 500 ..< 600:
            "Máy chủ engine gặp sự cố (\(status)). Thử lại hoặc đổi engine khác trong Settings."
        case 0:
            // Lỗi transport của URLSession là tiếng Anh; message do app tự viết thì giữ nguyên vì hữu ích hơn.
            isVietnamese(message) ? message : "Không kết nối được engine. Kiểm tra mạng rồi thử lại hoặc đổi engine."
        default:
            "Lỗi mạng (\(status)): \(message)"
        }
    }

    /// Message tiếng Việt do app tự viết luôn có dấu; text lỗi hệ thống/URLSession thì thuần ASCII.
    private static func isVietnamese(_ message: String) -> Bool {
        message.unicodeScalars.contains { $0.value > 127 }
    }
}
