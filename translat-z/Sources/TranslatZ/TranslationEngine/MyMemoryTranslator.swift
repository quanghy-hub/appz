import Foundation

@MainActor
public class MyMemoryTranslator: TranslationEngine {
    public let name = "MyMemory Translate"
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

        var components = URLComponents(string: "https://api.mymemory.translated.net/get")
        components?.queryItems = [
            URLQueryItem(name: "q", value: text),
            URLQueryItem(name: "langpair", value: "\(from.myMemoryCode)|\(to.myMemoryCode)")
        ]

        guard let url = components?.url else {
            throw NSError(domain: "MyMemoryTranslator", code: 400, userInfo: [NSLocalizedDescriptionKey: "Invalid URL"])
        }

        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        request.httpMethod = "GET"
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await session.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 200 else {
            let statusCode = (response as? HTTPURLResponse)?.statusCode ?? -1
            throw NSError(domain: "MyMemoryTranslator", code: statusCode, userInfo: [NSLocalizedDescriptionKey: "HTTP error: \(statusCode)"])
        }

        guard let json = try JSONSerialization.jsonObject(with: data, options: []) as? [String: Any],
              let responseData = json["responseData"] as? [String: Any],
              let primaryText = responseData["translatedText"] as? String
        else {
            throw NSError(domain: "MyMemoryTranslator", code: 500, userInfo: [NSLocalizedDescriptionKey: "Invalid JSON response"])
        }

        let status = json["responseStatus"] as? Int ?? 200
        guard status == 200 else {
            let detail = json["responseDetails"] as? String ?? "MyMemory translation failed"
            throw NSError(domain: "MyMemoryTranslator", code: status, userInfo: [NSLocalizedDescriptionKey: detail])
        }

        let knownErrorPrefixes = [
            "QUERY LENGTH LIMIT EXCEEDED",
            "MYMEMORY WARNING",
            "PLEASE SELECT TWO DISTINCT LANGUAGES",
            "INVALID LANGUAGE PAIR"
        ]
        let upperPrimary = primaryText.uppercased()
        if knownErrorPrefixes.contains(where: { upperPrimary.hasPrefix($0) }) {
            throw NSError(domain: "MyMemoryTranslator", code: status, userInfo: [NSLocalizedDescriptionKey: primaryText])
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
