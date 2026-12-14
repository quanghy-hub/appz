import Foundation

@MainActor
public class GoogleTranslator: TranslationEngine {
    public let name = "Google Translate"
    public let identifier: TranslationEngineIdentifier = .google
    public let failureDomain = "GoogleTranslator"

    private static let endpoint = "https://translate.googleapis.com/translate_a/single"

    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func translate(text: String, from: Language, to: Language) async throws -> TranslationResult {
        let transport = TranslationHTTPTransport(session: session, engine: name, domain: failureDomain, requiresCredentials: false)
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return transport.emptyTextResult(text: text, from: from, to: to)
        }

        let request = try makeRequest(text: text, from: from, to: to)
        let (data, _) = try await transport.send(request)
        let translatedText = try Self.parseTranslatedText(from: transport.jsonObject(from: data))

        return TranslationResult(
            text: translatedText,
            sourceText: text,
            sourceLanguage: from,
            targetLanguage: to,
            engineName: name
        )
    }

    /// Builds the Google web-endpoint request.
    /// - Throws: `TranslationEngineError.configuration` when the endpoint can't be built.
    func makeRequest(text: String, from: Language, to: Language) throws -> URLRequest {
        guard var components = URLComponents(string: Self.endpoint) else {
            throw TranslationEngineError.makeConfiguration(
                engine: name,
                domain: failureDomain,
                detail: "Google Translate has an invalid endpoint configured.",
                code: 400
            )
        }
        components.queryItems = [
            URLQueryItem(name: "client", value: "gtx"),
            URLQueryItem(name: "sl", value: from.googleCode),
            URLQueryItem(name: "tl", value: to.googleCode),
            URLQueryItem(name: "dt", value: "t"),
            URLQueryItem(name: "q", value: text)
        ]

        guard let url = components.url else {
            throw TranslationEngineError.makeConfiguration(
                engine: name,
                domain: failureDomain,
                detail: "Google Translate couldn't build the request URL.",
                code: 400
            )
        }

        return TranslationHTTPTransport(session: session, engine: name, domain: failureDomain, requiresCredentials: false)
            .baseRequest(url: url)
    }

    /// Parses `[[[translatedText, sourceText, …], …], …]`.
    /// - Throws: `TranslationEngineError.invalidResponse` for a malformed or empty payload.
    static func parseTranslatedText(from jsonObject: Any) throws -> String {
        guard let root = jsonObject as? [Any], let segments = root.first as? [Any] else {
            throw TranslationEngineError.makeInvalidResponse(
                engine: "Google Translate",
                domain: "GoogleTranslator",
                detail: "Google Translate returned an unexpected response."
            )
        }

        let translated = segments.compactMap { segment -> String? in
            guard let segmentArray = segment as? [Any] else { return nil }
            return segmentArray.first as? String
        }.joined()

        guard !translated.isEmpty else {
            throw TranslationEngineError.makeInvalidResponse(
                engine: "Google Translate",
                domain: "GoogleTranslator",
                detail: "Google Translate returned an empty translation."
            )
        }
        return translated
    }
}
