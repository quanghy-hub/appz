import Foundation

/// Shared HTTP plumbing for the network translation providers.
///
/// Centralises response validation and error mapping so every provider reports the same
/// typed failures (`network`, `authentication`, `rateLimited`, `invalidResponse`, `cancelled`).
@MainActor
struct TranslationHTTPTransport {
    let session: URLSession
    let engine: String
    let domain: String
    /// Keyless engines (Google/MyMemory) map 403 to rate limiting, not authentication.
    let requiresCredentials: Bool

    init(session: URLSession, engine: String, domain: String, requiresCredentials: Bool = true) {
        self.session = session
        self.engine = engine
        self.domain = domain
        self.requiresCredentials = requiresCredentials
    }

    static let defaultUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36"
    static let defaultTimeout: TimeInterval = 15

    /// Shared request skeleton: timeout + User-Agent + method for every provider.
    func baseRequest(url: URL, method: String = "GET", includeUserAgent: Bool = true) -> URLRequest {
        var request = URLRequest(url: url)
        request.timeoutInterval = Self.defaultTimeout
        request.httpMethod = method
        if includeUserAgent {
            request.setValue(Self.defaultUserAgent, forHTTPHeaderField: "User-Agent")
        }
        return request
    }

    /// Performs the request and validates the HTTP status.
    /// - Throws: `TranslationEngineError` for every transport/HTTP failure.
    func send(_ request: URLRequest) async throws -> (data: Data, response: HTTPURLResponse) {
        let data: Data
        let response: URLResponse
        do {
            try Task.checkCancellation()
            (data, response) = try await session.data(for: request)
        } catch {
            throw TranslationEngineError.makeTransportFailure(error, engine: engine, domain: domain)
        }

        guard let httpResponse = response as? HTTPURLResponse else {
            throw TranslationEngineError.makeInvalidResponse(
                engine: engine,
                domain: domain,
                detail: "\(engine) returned a response that wasn't HTTP."
            )
        }
        guard (200 ..< 300).contains(httpResponse.statusCode) else {
            throw TranslationEngineError.makeHTTPFailure(
                status: httpResponse.statusCode,
                engine: engine,
                domain: domain,
                requiresCredentials: requiresCredentials,
                retryAfter: Self.retryAfter(from: httpResponse.allHeaderFields)
            )
        }
        return (data, httpResponse)
    }

    /// Decodes a JSON object, mapping parse failures onto `invalidResponse`.
    func jsonObject(from data: Data) throws -> Any {
        do {
            return try JSONSerialization.jsonObject(with: data, options: [])
        } catch {
            throw TranslationEngineError.makeInvalidResponse(
                engine: engine,
                domain: domain,
                detail: "\(engine) returned a response that isn't valid JSON."
            )
        }
    }

    /// Decodes a JSON dictionary, mapping parse failures onto `invalidResponse`.
    func jsonDictionary(from data: Data) throws -> [String: Any] {
        guard let object = try jsonObject(from: data) as? [String: Any] else {
            throw TranslationEngineError.makeInvalidResponse(
                engine: engine,
                domain: domain,
                detail: "\(engine) returned an unexpected response."
            )
        }
        return object
    }

    /// Parses a `Retry-After` header (delta-seconds or HTTP-date) into a delay.
    static func retryAfter(from headers: [AnyHashable: Any]) -> Duration? {
        guard let raw = headers["Retry-After"] as? String else { return nil }
        let value = raw.trimmingCharacters(in: .whitespaces)
        if let seconds = Int(value) {
            return seconds > 0 ? .seconds(seconds) : nil
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        guard let date = formatter.date(from: value) else { return nil }
        let interval = date.timeIntervalSinceNow
        return interval > 0 ? .seconds(Int(interval.rounded(.up))) : nil
    }

    func emptyTextResult(text: String, from: Language, to: Language) -> TranslationResult {
        TranslationResult(
            text: "",
            sourceText: text,
            sourceLanguage: from,
            targetLanguage: to,
            engineName: engine
        )
    }
}
