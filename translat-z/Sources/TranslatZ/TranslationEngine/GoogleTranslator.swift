import Foundation

@MainActor
public class GoogleTranslator: TranslationEngine {
    public let name = "Google Translate"
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func translate(text: String, from: Language, to: Language) async throws -> TranslationResult {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return TranslationResult(
                text: "",
                sourceText: text,
                sourceLanguage: from,
                targetLanguage: to,
                engineName: name
            )
        }

        guard var components = URLComponents(string: "https://translate.googleapis.com/translate_a/single") else {
            throw NSError(domain: "GoogleTranslator", code: 400, userInfo: [NSLocalizedDescriptionKey: "Invalid base URL"])
        }
        components.queryItems = [
            URLQueryItem(name: "client", value: "gtx"),
            URLQueryItem(name: "sl", value: from.googleCode),
            URLQueryItem(name: "tl", value: to.googleCode),
            URLQueryItem(name: "dt", value: "t"),
            URLQueryItem(name: "q", value: text)
        ]

        guard let url = components.url else {
            throw NSError(domain: "GoogleTranslator", code: 400, userInfo: [NSLocalizedDescriptionKey: "Invalid URL"])
        }

        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        request.httpMethod = "GET"
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await session.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 200 else {
            let statusCode = (response as? HTTPURLResponse)?.statusCode ?? -1
            throw NSError(domain: "GoogleTranslator", code: statusCode, userInfo: [NSLocalizedDescriptionKey: "HTTP error: \(statusCode)"])
        }

        // Parse the response
        // Expected format: [[[translatedText, sourceText, ...], ...], ...]
        guard let jsonObject = try JSONSerialization.jsonObject(with: data, options: []) as? [Any],
              let segments = jsonObject.first as? [Any]
        else {
            throw NSError(domain: "GoogleTranslator", code: 500, userInfo: [NSLocalizedDescriptionKey: "Invalid JSON response"])
        }

        var translatedText = ""
        for segment in segments {
            if let segmentArray = segment as? [Any],
               let textSegment = segmentArray.first as? String
            {
                translatedText += textSegment
            }
        }

        return TranslationResult(
            text: translatedText,
            sourceText: text,
            sourceLanguage: from,
            targetLanguage: to,
            engineName: name
        )
    }
}
