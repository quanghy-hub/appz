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
            throw TranslationEngineError.makeHTTPFailure(status: httpResponse.statusCode, engine: engine, domain: domain)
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
