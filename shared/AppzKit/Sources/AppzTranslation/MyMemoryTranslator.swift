import Foundation

@MainActor
public class MyMemoryTranslator: TranslationEngine {
    public let name = "MyMemory Translate"
    public let identifier: TranslationEngineIdentifier = .myMemory
    public let failureDomain = "MyMemoryTranslator"

    private static let endpoint = "https://api.mymemory.translated.net/get"

    /// Payload prefixes MyMemory returns in `translatedText` instead of a translation.
    private static let knownErrorPrefixes = [
        "QUERY LENGTH LIMIT EXCEEDED",
        "MYMEMORY WARNING",
        "PLEASE SELECT TWO DISTINCT LANGUAGES",
        "INVALID LANGUAGE PAIR"
    ]

    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func translate(text: String, from: Language, to: Language) async throws -> TranslationResult {
        let transport = TranslationHTTPTransport(session: session, engine: name, domain: failureDomain, requiresCredentials: false)
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return transport.emptyTextResult(text: text, from: from, to: to)
        }

        var components = URLComponents(string: Self.endpoint)
        components?.queryItems = [
            URLQueryItem(name: "q", value: text),
            URLQueryItem(name: "langpair", value: "\(from.myMemoryCode)|\(to.myMemoryCode)")
        ]

        guard let url = components?.url else {
            throw TranslationEngineError.makeConfiguration(
                engine: name,
                domain: failureDomain,
                detail: "MyMemory Translate couldn't build the request URL.",
                code: 400
            )
        }

        let request = transport.baseRequest(url: url)

        let (data, _) = try await transport.send(request)
        let json = try transport.jsonDictionary(from: data)

        guard let responseData = json["responseData"] as? [String: Any],
              let primaryText = responseData["translatedText"] as? String
        else {
            throw TranslationEngineError.makeInvalidResponse(
                engine: name,
                domain: failureDomain,
                detail: "MyMemory Translate returned an unexpected response."
            )
        }

        // MyMemory sends responseStatus as a number or a string; a missing/garbage
        // status is an invalid response, never an assumed 200.
        guard let status = Self.parseResponseStatus(json["responseStatus"]) else {
            throw TranslationEngineError.makeInvalidResponse(
                engine: name,
                domain: failureDomain,
                detail: "MyMemory Translate returned a response without a valid status."
            )
        }
        let detail = json["responseDetails"] as? String ?? "MyMemory translation failed"
        guard status == 200 else {
            throw Self.error(forPayloadStatus: status, detail: detail)
        }

        if let errorText = Self.knownError(in: primaryText) {
            throw Self.error(forPayloadStatus: status, detail: errorText)
        }

        let translatedText = bestTranslation(
            from: json["matches"] as? [[String: Any]],
            primaryText: primaryText,
            sourceText: text
        )

        return TranslationResult(
            text: translatedText,
            sourceText: text,
            sourceLanguage: from,
            targetLanguage: to,
            engineName: name
        )
    }

    /// MyMemory reports quota/limit problems both as `responseStatus` and as text in
    /// `translatedText` while still answering HTTP 200.
    private static func error(forPayloadStatus status: Int, detail: String) -> TranslationEngineError {
        let upper = detail.uppercased()
        let isQuotaProblem = status == 403
            || status == 429
            || upper.hasPrefix("MYMEMORY WARNING")
            || upper.hasPrefix("QUERY LENGTH LIMIT EXCEEDED")
        if isQuotaProblem {
            return TranslationEngineError.makeRateLimited(
                engine: "MyMemory Translate",
                domain: "MyMemoryTranslator",
                detail: detail,
                code: status
            )
        }
        if upper.hasPrefix("INVALID LANGUAGE PAIR") || upper.hasPrefix("PLEASE SELECT TWO DISTINCT LANGUAGES") {
            return TranslationEngineError.makeUnsupportedLanguage(
                engine: "MyMemory Translate",
                domain: "MyMemoryTranslator",
                detail: detail,
                code: status
            )
        }
        return TranslationEngineError.makeInvalidResponse(
            engine: "MyMemory Translate",
            domain: "MyMemoryTranslator",
            detail: detail,
            code: status
        )
    }

    private static func knownError(in primaryText: String) -> String? {
        let upperPrimary = primaryText.uppercased()
        guard knownErrorPrefixes.contains(where: { upperPrimary.hasPrefix($0) }) else { return nil }
        return primaryText
    }

    /// Parses `responseStatus` sent as a JSON number (`200`) or string (`"200"`).
    static func parseResponseStatus(_ value: Any?) -> Int? {
        if let number = value as? NSNumber {
            return number.intValue
        }
        if let intValue = value as? Int {
            return intValue
        }
        if let string = value as? String {
            return Int(string.trimmingCharacters(in: .whitespaces))
        }
        return nil
    }

    private func bestTranslation(from matches: [[String: Any]]?, primaryText: String, sourceText: String) -> String {
        let normalizedSource = sourceText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let normalizedPrimary = primaryText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        guard normalizedPrimary == normalizedSource,
              let matches
        else {
            return primaryText
        }

        let candidates = matches.compactMap { match -> (text: String, score: Double)? in
            guard let translation = match["translation"] as? String else { return nil }
            let trimmed = translation.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, trimmed.lowercased() != normalizedSource else { return nil }

            let score: Double = if let matchScore = match["match"] as? Double {
                matchScore
            } else if let matchScore = match["match"] as? String {
                Double(matchScore) ?? 0
            } else {
                0
            }

            return (trimmed, score)
        }

        return candidates.max(by: { $0.score < $1.score })?.text ?? primaryText
    }
}
