import Foundation

/// Gemini 3.5 Transcribe Live qua BidiGenerateContent WebSocket.
/// Dùng manual VAD vì push-to-talk đã biết chính xác lúc bắt đầu/kết thúc;
/// SMART mode lo bỏ từ đệm, tự sửa ("à không...") và format số/ngày giờ.
@MainActor
final class GeminiLiveEngine: TranscriptionEngine {
    let kind: EngineKind = .gemini
    var onPartial: ((String) -> Void)?

    private let apiKey: String
    private let model: String
    private let session: URLSession
    private var socket: URLSessionWebSocketTask?
    private var receiveTask: Task<Void, Never>?
    private var transcript = ""
    private var interim = ""
    private var sessionActive = false
    private var setupComplete = false
    private var turnComplete = false
    private var failure: Error?
    /// Tăng mỗi lượt; frame/task mang token cũ không được ghi vào lượt mới.
    private var generation = 0
    /// Waiter đang chờ `setupComplete`; được đánh thức khi setup/lỗi/huỷ (không polling).
    private var setupWaiters: [CheckedContinuation<Void, Never>] = []

    init(apiKey: String, model: String, session: URLSession = .shared) {
        self.apiKey = apiKey
        self.model = model
        self.session = session
    }

    func begin(vocabulary: [String]) async throws {
        // Dọn socket/task của lượt trước trước khi mở lượt mới (tránh rò rỉ + ghi đè state).
        teardown()
        generation &+= 1
        transcript = ""
        interim = ""
        setupComplete = false
        turnComplete = false
        failure = nil

        do {
            try await open(vocabulary: vocabulary)
        } catch {
            DebugLog.write("gemini begin failed: \(error.localizedDescription)")
            // Mọi nhánh throw đều phải đóng socket và dừng receive task.
            teardown()
            throw error
        }
    }

    private func open(vocabulary: [String]) async throws {
        // Key chỉ nằm trong header: query string bị ghi vào log/proxy.
        guard let url = URL(string: Self.endpoint) else {
            throw DictationError.decoding("URL Gemini không hợp lệ")
        }

        var request = URLRequest(url: url)
        request.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
        let socket = session.webSocketTask(with: request)
        self.socket = socket
        sessionActive = true
        socket.resume()

        let token = generation
        receiveTask = Task { [weak self] in
            await self?.receiveLoop(generation: token)
        }

        try await send(setupMessage(vocabulary: vocabulary))

        // Phải chờ setupComplete rồi mới gửi audio (server bỏ qua frame đến sớm).
        try await waitForSetup(generation: token)
        // Frame lỗi không bao giờ đánh dấu setup xong: ưu tiên báo lỗi.
        if let failure {
            throw failure
        }
        guard setupComplete else { throw DictationError.engineUnavailable(.gemini) }

        // Manual VAD: mở lượt nói.
        try await send(["realtimeInput": ["activityStart": [String: Any]()]])
    }

    func append(_ samples: [Float]) async {
        // Bỏ qua audio đến sau end()/cancel() hoặc khi lượt đã lỗi.
        guard sessionActive, !turnComplete, failure == nil, !samples.isEmpty else { return }
        do {
            try await send([
                "realtimeInput": [
                    "audio": [
                        "mimeType": "audio/pcm;rate=16000",
                        "data": AudioPCM.int16Data(from: samples).base64EncodedString()
                    ]
                ]
            ])
        } catch {
            DebugLog.write("gemini append send error: \(error.localizedDescription)")
            // Giữ lỗi gửi đầu tiên để end() báo lỗi mạng thay vì im lặng.
            if failure == nil {
                failure = DictationError.http(status: 0, message: error.localizedDescription)
            }
        }
    }

    func end() async throws -> String {
        sessionActive = false
        // Manual VAD: đóng lượt nói để server chốt transcript. Gửi có trần ngắn: socket
        // khoẻ thì đi ngay, socket chết không được treo lượt chốt.
        try? await send(
            ["realtimeInput": ["activityEnd": [String: Any]()]],
            timeout: .milliseconds(1000)
        )

        // Transcript đã stream đủ trong lúc nói (SMART mode trả bản luỹ kế) nên chỉ cần
        // ân hạn ngắn cho delta cuối; chờ cả turnComplete như trước tốn ~2s vô ích.
        // Chưa có transcript thì chờ lâu hơn một chút để chốt kịp về trước khi fallback.
        let grace: Duration = transcript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? .milliseconds(800) : .milliseconds(250)
        await waitForTurnCompleteOrFailure(grace: grace)
        teardown()

        let finalText = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        let partialText = interim.trimmingCharacters(in: .whitespacesAndNewlines)
        // Transcript chốt được ưu tiên; interim cuối là lưới an toàn khi chưa có final.
        let text = finalText.isEmpty ? partialText : finalText
        if !text.isEmpty {
            return text
        }
        // Chỉ báo lỗi khi thật sự không có chữ nào.
        if let failure {
            throw failure
        }
        throw DictationError.emptyAudio
    }

    func cancel() async {
        teardown()
        generation &+= 1
        transcript = ""
        interim = ""
        setupComplete = false
        turnComplete = false
        failure = nil
    }

    /// Huỷ mọi thứ thuộc transport; an toàn khi gọi nhiều lần.
    private func teardown() {
        sessionActive = false
        receiveTask?.cancel()
        receiveTask = nil
        socket?.cancel(with: .goingAway, reason: nil)
        socket = nil
        // Không để waiter treo khi transport đã đóng.
        resumeSetupWaiters()
    }

    // MARK: - Transport

    private static let endpoint =
        "wss://generativelanguage.googleapis.com/ws/google.ai.generativelanguage.v1beta"
            + ".GenerativeService.BidiGenerateContent"

    private func send(_ object: [String: Any], timeout: Duration = .seconds(10)) async throws {
        guard let socket else { throw DictationError.cancelled }
        let data = try JSONSerialization.data(withJSONObject: object)
        guard let json = String(data: data, encoding: .utf8) else {
            throw DictationError.decoding("Không mã hoá được message")
        }
        // `URLSessionWebSocketTask.send` không đáp ứng huỷ Task: quá trần hoặc bị huỷ
        // thì phải tự đóng socket để send đang chờ dứt ra ngay thay vì treo hàng chục giây.
        let timeoutTask = Task {
            try? await Task.sleep(for: timeout)
            guard !Task.isCancelled else { return }
            socket.cancel(with: .goingAway, reason: nil)
        }
        defer { timeoutTask.cancel() }
        try await withTaskCancellationHandler {
            try await socket.send(.string(json))
        } onCancel: {
            socket.cancel(with: .goingAway, reason: nil)
        }
    }

    private func receiveLoop(generation token: Int) async {
        guard let socket else { return }
        while !Task.isCancelled {
            do {
                let message = try await socket.receive()
                guard token == generation else { return }
                handle(message, generation: token)
            } catch {
                // Lượt đã bị thay thế: lỗi transport của socket cũ không liên quan lượt mới.
                guard token == generation else { return }
                DebugLog.write("gemini receive error: \(error.localizedDescription)")
                // Lượt đã chốt thì lỗi transport không còn ý nghĩa.
                if Task.isCancelled || turnComplete {
                    return
                }
                if failure == nil {
                    failure = DictationError.http(status: 0, message: error.localizedDescription)
                }
                return
            }
        }
    }

    private func handle(_ message: URLSessionWebSocketTask.Message, generation token: Int) {
        switch message {
        case let .string(text):
            handle(text, generation: token)
        case let .data(data):
            if let text = String(data: data, encoding: .utf8) {
                handle(text, generation: token)
            }
        @unknown default:
            break
        }
    }

    /// Frame server: setupComplete | serverContent.inputTranscription (final, cumulative
    /// trong SMART mode) | serverContent.interimInputTranscription (tạm thời) | turnComplete.
    private func handle(_ json: String, generation token: Int) {
        guard token == generation,
              let data = json.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data)
        else { return }

        if Self.findValue(forKey: "setupComplete", in: object) != nil {
            setupComplete = true
            DebugLog.write("gemini setupComplete")
            resumeSetupWaiters()
        }

        let errorObject = Self.findValue(forKey: "error", in: object) as? [String: Any]
        if let message = errorObject?["message"] as? String {
            DebugLog.write("gemini error: \(message)")
            // Frame lỗi KHÔNG được set setupComplete/turnComplete: nếu set thì wait loop
            // sẽ thoát và begin()/end() báo thành công sai.
            if !turnComplete, failure == nil {
                failure = DictationError.http(status: 0, message: message)
            }
            resumeSetupWaiters()
            return
        }

        if let final = Self.findTranscriptionText(named: "inputTranscription", in: object) {
            // SMART mode trả toàn bộ transcript luỹ kế → thay, không cộng dồn.
            transcript = final
            interim = ""
            onPartial?(final)
        }
        if let partial = Self.findTranscriptionText(named: "interimInputTranscription", in: object) {
            interim = partial
            onPartial?(transcript.isEmpty ? partial : transcript)
        }
        let didCompleteTurn = Self.findValue(forKey: "turnComplete", in: object) as? Bool == true
        if didCompleteTurn {
            turnComplete = true
        }
    }

    /// Tìm `{ "<name>": { "text": "..." } }` ở bất kỳ độ sâu nào.
    nonisolated static func findTranscriptionText(named name: String, in object: Any) -> String? {
        guard let dictionary = object as? [String: Any] else {
            if let array = object as? [Any] {
                for value in array {
                    if let found = findTranscriptionText(named: name, in: value) {
                        return found
                    }
                }
            }
            return nil
        }
        if let node = dictionary[name] as? [String: Any], let text = node["text"] as? String {
            return text
        }
        for value in dictionary.values {
            if let found = findTranscriptionText(named: name, in: value) {
                return found
            }
        }
        return nil
    }

    nonisolated static func findValue(forKey key: String, in object: Any) -> Any? {
        if let dictionary = object as? [String: Any] {
            // `setupComplete` là object rỗng: trả dictionary rỗng thay vì nil.
            if let value = dictionary[key] {
                return value
            }
            for value in dictionary.values {
                if let found = findValue(forKey: key, in: value) {
                    return found
                }
            }
        }
        if let array = object as? [Any] {
            for value in array {
                if let found = findValue(forKey: key, in: value) {
                    return found
                }
            }
        }
        return nil
    }
}

private extension GeminiLiveEngine {
    /// Chờ tối đa 10s cho handshake; quá hạn thì báo lỗi mạng tạm thời (retryable).
    static let setupTimeout: Duration = .seconds(10)
    static let setupTimeoutError =
        DictationError.http(status: 0, message: "Gemini không xác nhận setup trong 10s")

    /// Chờ `setupComplete` (hoặc frame lỗi) mà không busy-wait: receive loop đánh thức
    /// waiter qua continuation. Huỷ task → `.cancelled`; quá 10s → lỗi timeout rõ ràng.
    func waitForSetup(generation token: Int) async throws {
        if setupComplete || failure != nil {
            return
        }

        let timeoutTask = Task { [weak self] in
            do {
                try await Task.sleep(for: Self.setupTimeout)
            } catch {
                // Bị huỷ: đã có tín hiệu khác đánh thức waiter.
                return
            }
            guard let self, token == generation, failure == nil, !setupComplete else { return }
            failure = Self.setupTimeoutError
            resumeSetupWaiters()
        }
        defer { timeoutTask.cancel() }

        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                // Frame có thể tới giữa lúc kiểm tra và lúc đăng ký waiter.
                if setupComplete || failure != nil {
                    continuation.resume()
                } else {
                    setupWaiters.append(continuation)
                }
            }
        } onCancel: {
            // Handler không ở MainActor: hop sang MainActor để resume waiter.
            Task { @MainActor [weak self] in self?.resumeSetupWaiters() }
        }

        if token != generation || Task.isCancelled {
            throw DictationError.cancelled
        }
    }

    /// Chờ tối đa `grace` cho `turnComplete` sau activityEnd; lỗi thì thoát ngay.
    private func waitForTurnCompleteOrFailure(grace: Duration) async {
        let step = Duration.milliseconds(10)
        var waited: Duration = .zero
        while !turnComplete, failure == nil, waited < grace {
            try? await Task.sleep(for: step)
            waited += step
        }
    }

    /// Đánh thức mọi waiter đang chờ setup (thành công, lỗi, timeout hoặc teardown).
    func resumeSetupWaiters() {
        guard !setupWaiters.isEmpty else { return }
        let waiters = setupWaiters
        setupWaiters.removeAll()
        for waiter in waiters {
            waiter.resume()
        }
    }

    /// Tách khỏi thân class để giữ type body dưới 250 dòng.
    func setupMessage(vocabulary: [String]) -> [String: Any] {
        var transcription: [String: Any] = ["mode": "SMART"]
        // Rỗng = tự nhận diện, cần cho câu trộn Việt–Anh.
        transcription["languageCodes"] = [String]()
        if !vocabulary.isEmpty {
            transcription["customVocabulary"] = Array(vocabulary.prefix(100))
        }
        return [
            "setup": [
                "model": "models/\(model)",
                "generationConfig": ["responseModalities": ["TEXT"]],
                "inputAudioTranscription": transcription,
                "realtimeInputConfig": [
                    "automaticActivityDetection": ["disabled": true]
                ]
            ]
        ]
    }
}
