import Foundation
import os
import Testing

/// Mock URLProtocol isolated per request handler for deterministic GroqEngine tests.
private final class GroqMockURLProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var handler: (@Sendable (URLRequest) throws -> (HTTPURLResponse, Data))?

    override static func canInit(with _: URLRequest) -> Bool { true }
    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handler = Self.handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        do {
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

@Suite("GroqEngine", .serialized)
@MainActor
struct GroqEngineTests {
    private func makeSession() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [GroqMockURLProtocol.self]
        return URLSession(configuration: config)
    }

    private func loudSamples() -> [Float] {
        [Float](repeating: 0.25, count: AudioPCM.sampleRate / 2)
    }

    @Test("multipartBody encodes sorted form fields and file payload with boundary")
    func multipartBodyFormat() throws {
        let body = GroqEngine.multipartBody(
            fields: ["model": "whisper-large-v3", "language": "vi"],
            file: GroqEngine.MultipartFile(
                field: "file",
                filename: "dictation.wav",
                mimeType: "audio/wav",
                data: Data("WAV".utf8)
            ),
            boundary: "test-boundary"
        )
        let text = String(data: body, encoding: .utf8) ?? ""
        let langRange = text.range(of: "name=\"language\"")
        let modelRange = text.range(of: "name=\"model\"")
        #expect(try langRange != nil && modelRange != nil && #require(langRange?.lowerBound) < #require(modelRange?.lowerBound))
        #expect(text.contains("filename=\"dictation.wav\""))
        #expect(text.contains("Content-Type: audio/wav\r\n\r\nWAV"))
        #expect(text.hasSuffix("\r\n--test-boundary--\r\n"))
    }

    @Test("end() throws emptyAudio without network call when buffer has no speech")
    func emptyAudioSkipsUpload() async {
        let called = OSAllocatedUnfairLock(initialState: false)
        GroqMockURLProtocol.handler = { _ in
            called.withLock { $0 = true }
            let response = HTTPURLResponse(
                url: URL(string: "https://api.groq.com/openai/v1/audio/transcriptions")!,
                statusCode: 200,
                httpVersion: nil,
                headerFields: nil
            )!
            return (response, Data(#"{"text":"nope"}"#.utf8))
        }
        let engine = GroqEngine(apiKey: "k", session: makeSession())
        try? await engine.begin(vocabulary: [])
        await engine.append([Float](repeating: 0, count: 1600))
        do {
            _ = try await engine.end()
            Issue.record("Expected emptyAudio")
        } catch let error as DictationError {
            #expect(error == .emptyAudio)
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
        #expect(!called.withLock { $0 })
    }

    @Test("end() decodes trimmed transcript on HTTP 200")
    func endDecodesTranscript() async throws {
        GroqMockURLProtocol.handler = { request in
            #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer test-key")
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (response, Data(#"{"text":"  Xin chào thế giới  "}"#.utf8))
        }
        let engine = GroqEngine(apiKey: "test-key", session: makeSession())
        try await engine.begin(vocabulary: ["Swift"])
        await engine.append(loudSamples())
        let result = try await engine.end()
        #expect(result == "Xin chào thế giới")
    }

    @Test("end() surfaces HTTP status errors")
    func endSurfacesHTTPError() async throws {
        GroqMockURLProtocol.handler = { request in
            let response = HTTPURLResponse(url: request.url!, statusCode: 401, httpVersion: nil, headerFields: nil)!
            return (response, Data("unauthorized".utf8))
        }
        let engine = GroqEngine(apiKey: "bad", session: makeSession())
        try await engine.begin(vocabulary: [])
        await engine.append(loudSamples())
        do {
            _ = try await engine.end()
            Issue.record("Expected HTTP 401")
        } catch let DictationError.http(status, _) {
            #expect(status == 401)
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }
}
