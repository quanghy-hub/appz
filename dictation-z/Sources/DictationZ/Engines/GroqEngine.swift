import Foundation

/// Groq Whisper large-v3: batch, chỉ trả kết quả sau khi thả phím.
/// Free tier 8 giờ audio/ngày, endpoint tương thích OpenAI.
@MainActor
final class GroqEngine: TranscriptionEngine {
    let kind: EngineKind = .groq
    var onPartial: ((String) -> Void)?

    private let apiKey: String
    private let model: String
    private let session: URLSession
    private var samples: [Float] = []
    private var upload: Task<String, any Error>?
    private var isActive = false
    /// Từ chuyên ngành của lượt hiện tại, gửi kèm làm `prompt` cho Whisper.
    private var vocabulary: [String] = []
    /// Whisper chỉ đọc ~224 token prompt: cắt bớt để không phí và không bị cắt cụt giữa từ.
    private static let maxPromptTerms = 20
    private static let maxPromptLength = 900

    init(apiKey: String, model: String = "whisper-large-v3", session: URLSession = .shared) {
        self.apiKey = apiKey
        self.model = model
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
        guard !samples.isEmpty, AudioPCM.rms(samples) > 0.001 else {
            samples.removeAll(keepingCapacity: false)
            isActive = false
            throw DictationError.emptyAudio
        }
        let audio = AudioPCM.wav(from: samples)
        samples.removeAll(keepingCapacity: false)
        isActive = false

        let request = try makeRequest(audio: audio)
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

    private static let endpoint = "https://api.groq.com/openai/v1/audio/transcriptions"

    /// Prompt gợi ý từ chuyên ngành: tối đa 20 từ, cắt còn 900 ký tự.
    private func prompt() -> String? {
        let joined = vocabulary.prefix(Self.maxPromptTerms).joined(separator: ", ")
        guard !joined.isEmpty else { return nil }
        return String(joined.prefix(Self.maxPromptLength))
    }

    private func makeRequest(audio: Data) throws -> URLRequest {
        guard let url = URL(string: Self.endpoint) else {
            throw DictationError.http(status: 0, message: "Endpoint Groq không hợp lệ")
        }
        var request = URLRequest(url: url)
        // Trần tường minh thay vì mặc định 60s của URLSession: quá hạn thì fallback Apple.
        request.timeoutInterval = 20
        request.httpMethod = "POST"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        var fields = ["model": model, "response_format": "json", "temperature": "0", "language": "vi"]
        if let prompt = prompt() {
            fields["prompt"] = prompt
        }
        request.httpBody = Self.multipartBody(
            fields: fields,
            fileField: "file",
            filename: "dictation.wav",
            mimeType: "audio/wav",
            fileData: audio
        )
        request.setValue(
            "multipart/form-data; boundary=\(Self.boundary)",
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
            // Lỗi transport (mất mạng, timeout, DNS) là tạm thời: gói thành .http(status: 0).
            throw DictationError.http(status: 0, message: error.localizedDescription)
        }
        guard !Task.isCancelled else { throw DictationError.cancelled }
        guard let http = response as? HTTPURLResponse else {
            throw DictationError.http(status: 0, message: "Không có phản hồi")
        }
        guard (200 ..< 300).contains(http.statusCode) else {
            let body = String(data: data, encoding: .utf8) ?? ""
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

    static let boundary = "dictationz-\(UUID().uuidString)"

    static func multipartBody(
        fields: [String: String],
        fileField: String,
        filename: String,
        mimeType: String,
        fileData: Data
    ) -> Data {
        var body = Data()
        for (name, value) in fields.sorted(by: { $0.key < $1.key }) {
            body.append(contentsOf: Array("--\(boundary)\r\n".utf8))
            body.append(contentsOf: Array("Content-Disposition: form-data; name=\"\(name)\"\r\n\r\n".utf8))
            body.append(contentsOf: Array("\(value)\r\n".utf8))
        }
        body.append(contentsOf: Array("--\(boundary)\r\n".utf8))
        body.append(contentsOf: Array(
            "Content-Disposition: form-data; name=\"\(fileField)\"; filename=\"\(filename)\"\r\n".utf8
        ))
        body.append(contentsOf: Array("Content-Type: \(mimeType)\r\n\r\n".utf8))
        body.append(fileData)
        body.append(contentsOf: Array("\r\n--\(boundary)--\r\n".utf8))
        return body
    }
}
