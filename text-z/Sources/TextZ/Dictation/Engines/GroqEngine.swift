import Foundation

/// Groq Whisper large-v3: batch, chỉ trả kết quả sau khi thả phím.
/// Free tier 8 giờ audio/ngày, endpoint tương thích OpenAI.
@MainActor
final class GroqEngine: TranscriptionEngine {
    let kind: EngineKind = .groq
    var onPartial: ((String) -> Void)?

    private let apiKey: String
    private let model: String
    /// Ngôn ngữ Whisper; nil/rỗng là bỏ field để server tự nhận diện (không ép một ngôn ngữ mặc định).
    private let language: String?
    private let session: URLSession
    private var samples: [Float] = []
    private var upload: Task<String, any Error>?
    private var isActive = false
    /// Từ chuyên ngành của lượt hiện tại, gửi kèm làm `prompt` cho Whisper.
    private var vocabulary: [String] = []
    /// Whisper chỉ đọc ~224 token prompt: nâng trần từ để không cắt mất từ vựng theo app đích (đã có `maxPromptLength`).
    private static let maxPromptTerms = 80
    private static let maxPromptLength = 900

    init(apiKey: String, model: String = "whisper-large-v3", language: String? = nil, session: URLSession = .shared) {
        self.apiKey = apiKey
        self.model = model
        self.language = language
        self.session = session
    }

    func begin(vocabulary: [String]) async throws {
        // Huỷ upload của lượt trước (nếu còn) để kết quả cũ không ghi vào phiên mới.
        upload?.cancel()
        upload = nil
        samples.removeAll(keepingCapacity: true)
        self.vocabulary = vocabulary
        isActive = true
    }

    func append(_ newSamples: [Float]) async {
        // Bỏ qua audio đến sau end()/cancel().
        guard isActive, !newSamples.isEmpty else { return }
        samples.append(contentsOf: newSamples)
    }

    func end() async throws -> String {
        try Task.checkCancellation()
        guard !samples.isEmpty, AudioPCM.hasSpeech(samples) else {
            samples.removeAll(keepingCapacity: false)
            isActive = false
            throw DictationError.emptyAudio
        }
        let capturedSamples = samples
        let capturedPrompt = prompt()
        let capturedModel = model
        let capturedLanguage = language
        let capturedKey = apiKey
        samples.removeAll(keepingCapacity: false)
        isActive = false

        // Encode WAV + multipart ngoài MainActor để câu dài (tới 5 phút) không làm khựng UI.
        let encodeTask = Task.detached(priority: .userInitiated) {
            try Task.checkCancellation()
            let audio = AudioPCM.wav(from: capturedSamples)
            try Task.checkCancellation()
            return try Self.buildRequest(
                audio: audio,
                apiKey: capturedKey,
                model: capturedModel,
                language: capturedLanguage,
                prompt: capturedPrompt
            )
        }
        let request = try await withTaskCancellationHandler {
            try await encodeTask.value
        } onCancel: {
            encodeTask.cancel()
        }
        try Task.checkCancellation()
        let upload = Task { try await self.transcribe(request) }
        self.upload = upload
        defer {
            // Chỉ xoá sau khi await xong, để cancel() trong lúc chờ vẫn huỷ được task này.
            if self.upload == upload {
                self.upload = nil
            }
        }
        // Task của engine bị huỷ (cancel()/thoát app) thì upload đang bay cũng phải huỷ theo.
        return try await withTaskCancellationHandler {
            try await upload.value
        } onCancel: {
            upload.cancel()
        }
    }

    func cancel() async {
        isActive = false
        // Không huỷ thì upload đang bay vẫn xong và gọi onPartial sau khi đã huỷ.
        upload?.cancel()
        upload = nil
        samples.removeAll(keepingCapacity: false)
    }

    // MARK: - Request

    private nonisolated static let endpoint = "https://api.groq.com/openai/v1/audio/transcriptions"

    /// Câu mẫu song ngữ Việt–Anh kèm từ vựng chuyên ngành giúp Whisper giữ dấu câu và thuật ngữ tự nhiên hơn.
    static func buildPrompt(from vocabulary: [String]) -> String? {
        let prefix = "Ghi chú tiếng Việt trộn thuật ngữ tiếng Anh tự nhiên, đúng dấu câu."
        let terms = vocabulary.prefix(maxPromptTerms).joined(separator: ", ")
        guard !terms.isEmpty else { return prefix }
        var joined = "\(prefix) Từ vựng: \(terms)."
        if joined.count > maxPromptLength {
            joined = String(joined.prefix(maxPromptLength))
            // Cắt ngược về dấu ngăn thuật ngữ gần nhất để không cụt giữa từ; không có thì giữ cắt cứng.
            if let cut = joined.lastIndex(where: { $0 == "," || $0 == " " }) {
                joined = String(joined[..<cut])
            }
            joined = joined.trimmingCharacters(in: CharacterSet(charactersIn: ", "))
        }
        return joined.isEmpty ? nil : joined
    }

    private func prompt() -> String? {
        Self.buildPrompt(from: vocabulary)
    }

    private nonisolated static func buildRequest(
        audio: Data,
        apiKey: String,
        model: String,
        language: String?,
        prompt: String?
    ) throws -> URLRequest {
        guard let url = URL(string: endpoint) else {
            throw DictationError.http(status: 0, message: "Endpoint Groq không hợp lệ")
        }
        var request = URLRequest(url: url)
        // Trần tường minh thay vì mặc định 60s của URLSession: quá hạn thì fallback Apple.
        request.timeoutInterval = 20
        request.httpMethod = "POST"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        var fields = ["model": model, "response_format": "json", "temperature": "0"]
        // Không có preference ngôn ngữ thì bỏ field: Whisper tự nhận diện thay vì bị ép một ngôn ngữ.
        if let language, !language.isEmpty {
            fields["language"] = language
        }
        if let prompt {
            fields["prompt"] = prompt
        }
        // Boundary mới cho từng request để không bao giờ trùng với dữ liệu của lần gửi khác.
        let boundary = Self.newBoundary()
        request.httpBody = Self.multipartBody(
            fields: fields,
            file: MultipartFile(field: "file", filename: "dictation.wav", mimeType: "audio/wav", data: audio),
            boundary: boundary
        )
        request.setValue(
            "multipart/form-data; boundary=\(boundary)",
            forHTTPHeaderField: "Content-Type"
        )
        return request
    }

    private func transcribe(_ request: URLRequest) async throws -> String {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            if Task.isCancelled || error is CancellationError {
                throw DictationError.cancelled
            }
            // Lỗi transport (mất mạng, timeout, DNS) là tạm thời: log raw tại đây, UI hiện thông điệp chung.
            DebugLog.write("groq transport error: \(error.localizedDescription)")
            throw DictationError.http(status: 0, message: error.localizedDescription)
        }
        guard !Task.isCancelled else { throw DictationError.cancelled }
        guard let http = response as? HTTPURLResponse else {
            throw DictationError.http(status: 0, message: "Không có phản hồi")
        }
        guard (200 ..< 300).contains(http.statusCode) else {
            let body = String(data: data, encoding: .utf8) ?? ""
            // Log raw body để chẩn đoán; UI không hiện body thô mà hiện thông điệp chung theo status.
            DebugLog.write("groq http \(http.statusCode): \(String(body.prefix(300)))")
            throw DictationError.http(status: http.statusCode, message: String(body.prefix(300)))
        }
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let text = object["text"] as? String
        else { throw DictationError.decoding("Groq không trả về text") }

        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw DictationError.emptyAudio }
        // Đã huỷ trong lúc parse: không gọi onPartial, không trả text cho phiên đã bỏ.
        guard !Task.isCancelled else { throw DictationError.cancelled }
        onPartial?(trimmed)
        return trimmed
    }

    // MARK: - Multipart

    /// Boundary multipart mới cho từng request (uuid ngẫu nhiên, không tái dùng giữa các lần gửi).
    nonisolated static func newBoundary() -> String {
        "textz-\(UUID().uuidString)"
    }

    struct MultipartFile: Sendable {
        let field: String
        let filename: String
        let mimeType: String
        let data: Data
    }

    nonisolated static func multipartBody(fields: [String: String], file: MultipartFile, boundary: String) -> Data {
        var body = Data()
        for (name, value) in fields.sorted(by: { $0.key < $1.key }) {
            body.append(contentsOf: "--\(boundary)\r\n".utf8)
            body.append(contentsOf: "Content-Disposition: form-data; name=\"\(name)\"\r\n\r\n".utf8)
            body.append(contentsOf: "\(value)\r\n".utf8)
        }
        body.append(contentsOf: "--\(boundary)\r\n".utf8)
        body.append(contentsOf: "Content-Disposition: form-data; name=\"\(file.field)\"; filename=\"\(file.filename)\"\r\n".utf8)
        body.append(contentsOf: "Content-Type: \(file.mimeType)\r\n\r\n".utf8)
        body.append(file.data)
        body.append(contentsOf: "\r\n--\(boundary)--\r\n".utf8)
        return body
    }
}
