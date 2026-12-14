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
    /// Engine chỉ kịp có transcript một phần (hết hạn chờ chốt): mang theo phần đó
    /// để session dùng làm dự phòng khi mọi engine đều không thành công.
    case incomplete(partial: String)
    case noEngineSucceeded([String])

    public var errorDescription: String? {
        switch self {
        case .microphonePermissionDenied: L10n.string("dictation.error.microphonePermissionDenied")
        case .speechPermissionDenied: L10n.string("dictation.error.speechPermissionDenied")
        case let .missingAPIKey(kind): L10n.format("dictation.error.missingAPIKeyFormat", kind.displayName)
        case let .engineUnavailable(kind): L10n.format("dictation.error.engineUnavailableFormat", kind.displayName)
        case .emptyAudio: L10n.string("dictation.error.emptyAudio")
        case .cancelled: L10n.string("dictation.error.cancelled")
        case let .http(status, message): Self.httpDescription(status: status, message: message)
        case let .decoding(message): L10n.format("dictation.error.decodingFormat", message)
        case .incomplete:
            // Phần transcript một phần chỉ đi vào kết quả khi session dùng làm dự phòng;
            // tới được UI thì chỉ báo lỗi chung để thử lại/đổi engine.
            L10n.string("dictation.error.httpConnectionFailed")
        case let .noEngineSucceeded(errors): L10n.format("dictation.error.noEngineSucceededFormat", errors.joined(separator: "; "))
        }
    }

}

/// Câu hiển thị cho lỗi HTTP. 429/5xx là lỗi tạm thời nên gợi ý thử lại hoặc đổi engine,
/// và không bao giờ lộ text tiếng Anh của URLSession ra overlay.
extension DictationError {
    public static func httpDescription(status: Int, message: String) -> String {
        switch status {
        case 429:
            L10n.string("dictation.error.httpTooManyRequests")
        case 500 ..< 600:
            L10n.format("dictation.error.httpServerErrorFormat", status)
        case 0:
            // Lỗi transport: raw message đã được caller ghi DebugLog; UI chỉ hiện thông điệp chung đã dịch.
            L10n.string("dictation.error.httpConnectionFailed")
        default:
            // Không suy đoán loại lỗi từ nội dung message (vd dấu tiếng Việt): raw đã log ở nơi ném.
            L10n.format("dictation.error.httpNetworkErrorFormat", status, L10n.string("dictation.error.httpConnectionFailed"))
        }
    }

    /// Transcript một phần mang theo khi lỗi là `.incomplete`; rỗng coi như không có.
    public var incompletePartial: String? {
        switch self {
        case let .incomplete(partial):
            let trimmed = partial.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        default:
            return nil
        }
    }
}
