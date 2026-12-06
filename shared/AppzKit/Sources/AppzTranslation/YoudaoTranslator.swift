import CryptoKit
import Foundation

@MainActor
public class YoudaoTranslator: TranslationEngine {
    public let name = "Youdao Translate"
    public let identifier: TranslationEngineIdentifier = .youdao
    public let failureDomain = "YoudaoTranslator"

    private static let officialEndpoint = "https://openapi.youdao.com/api"
    private static let suggestEndpoint = "https://dict.youdao.com/suggest"
    private static let userAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36"
    private static let timeout: TimeInterval = 15

    // Credentials for Youdao Zhiyun (optional)
    private var appId: String?
    private var appKey: String?
    private let session: URLSession

    public init(appId: String? = nil, appKey: String? = nil, session: URLSession = .shared) {
        self.appId = appId
        self.appKey = appKey
        self.session = session
    }

    public func updateCredentials(appId: String?, appKey: String?) {
        self.appId = appId
        self.appKey = appKey
    }

    /// `true` when an App ID + Key are configured, i.e. the official API is used.
    public var hasCredentials: Bool {
        guard let appId, !appId.isEmpty, let appKey, !appKey.isEmpty else { return false }
        return true
    }

    public func translate(text: String, from: Language, to: Language) async throws -> TranslationResult {
        let transport = TranslationHTTPTransport(session: session, engine: name, domain: failureDomain)
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return transport.emptyTextResult(text: text, from: from, to: to)
        }

        // Use the official Youdao Zhiyun API when credentials are configured
        if let appId, !appId.isEmpty, let appKey, !appKey.isEmpty {
            return try await translateOfficial(text: text, from: from, to: to, appId: appId, appKey: appKey)
        }

        // Free mode: only supports English-Chinese through the suggest API
        if (from == .english && to == .chinese) || (from == .chinese && to == .english) {
            return try await translateFree(text: text, from: from, to: to)
        }

        // Fall back to Google Translate for other language pairs (English-Vietnamese, Vietnamese-English)
        let google = GoogleTranslator(session: session)
        let googleResult = try await google.translate(text: text, from: from, to: to)

        let notice = "Free Youdao does not support English-Vietnamese, so Google was used automatically. "
            + "Add an App ID & Key in Settings to use Youdao."

        return TranslationResult(
            id: googleResult.id,
            text: googleResult.text,
            sourceText: text,
            sourceLanguage: from,
            targetLanguage: to,
            engineName: name + " (Google Fallback)",
            fallbackNotice: notice
        )
    }

    private func translateOfficial(text: String, from: Language, to: Language, appId: String, appKey: String) async throws -> TranslationResult {
        let transport = TranslationHTTPTransport(session: session, engine: name, domain: failureDomain)
        guard let url = URL(string: Self.officialEndpoint) else {
            throw TranslationEngineError.makeConfiguration(
                engine: name,
                domain: failureDomain,
                detail: "Youdao Translate has an invalid endpoint configured.",
                code: 400
            )
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = Self.timeout
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")

        let salt = UUID().uuidString
        let curtime = String(Int(Date().timeIntervalSince1970))

        let sign = Self.calculateSign(appId: appId, text: text, salt: salt, curtime: curtime, appKey: appKey)

        // Build the body with strict application/x-www-form-urlencoded encoding. URLComponents'
        // percentEncodedQuery leaves a literal `+` unescaped, which a form server decodes as a space
        // and the signed `q` no longer matches the value that was signed.
        request.httpBody = Self.formURLEncodedBody([
            ("q", text),
            ("from", from.youdaoCode),
            ("to", to.youdaoCode),
            ("appKey", appId),
            ("salt", salt),
            ("sign", sign),
            ("signType", "v3"),
            ("curtime", curtime)
        ]).data(using: .utf8)

        let (data, _) = try await transport.send(request)
        let json = try transport.jsonDictionary(from: data)

        if let errorCode = json["errorCode"] as? String, errorCode != "0" {
            throw Self.error(forYoudaoCode: errorCode)
        }

        guard let translations = json["translation"] as? [String], let translatedText = translations.first, !translatedText.isEmpty else {
            throw TranslationEngineError.makeInvalidResponse(
                engine: name,
                domain: failureDomain,
                detail: "No translation found in the Youdao response."
            )
        }

        return TranslationResult(
            text: translatedText,
            sourceText: text,
            sourceLanguage: from,
            targetLanguage: to,
            engineName: name + " (Official)"
        )
    }

    private func translateFree(text: String, from: Language, to: Language) async throws -> TranslationResult {
        let transport = TranslationHTTPTransport(session: session, engine: name, domain: failureDomain)
        guard var components = URLComponents(string: Self.suggestEndpoint) else {
            throw TranslationEngineError.makeConfiguration(
                engine: name,
                domain: failureDomain,
                detail: "Youdao Translate has an invalid endpoint configured.",
                code: 400
            )
        }
        components.queryItems = [
            URLQueryItem(name: "q", value: text),
            URLQueryItem(name: "num", value: "1"),
            URLQueryItem(name: "doctype", value: "json")
        ]

        guard let url = components.url else {
            throw TranslationEngineError.makeConfiguration(
                engine: name,
                domain: failureDomain,
                detail: "Youdao Translate couldn't build the request URL.",
                code: 400
            )
        }

        var request = URLRequest(url: url)
        request.timeoutInterval = Self.timeout
        request.httpMethod = "GET"
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")

        let (data, _) = try await transport.send(request)
        let json = try transport.jsonDictionary(from: data)

        guard let dataDict = json["data"] as? [String: Any],
              let entries = dataDict["entries"] as? [[String: Any]],
              let firstEntry = entries.first,
              let explain = firstEntry["explain"] as? String,
              !explain.isEmpty
        else {
            throw TranslationEngineError.makeInvalidResponse(
                engine: name,
                domain: failureDomain,
                detail: "No dictionary entries found for this query.",
                code: 404
            )
        }

        return TranslationResult(
            text: explain,
            sourceText: text,
            sourceLanguage: from,
            targetLanguage: to,
            engineName: name + " (Suggest)"
        )
    }

    /// Maps a Youdao API error code onto a typed failure. Credential codes surface as
    /// `authentication` so the manager can fall back to another configured engine.
    nonisolated static func error(forYoudaoCode errorCode: String) -> TranslationEngineError {
        let detail = "Youdao API error \(errorCode): \(youdaoCodeDescription(errorCode))"
        if YoudaoErrorCodes.credential.contains(errorCode) {
            return TranslationEngineError.makeAuthenticationFailure(
                engine: "Youdao Translate",
                domain: "YoudaoTranslator",
                detail: detail,
                code: 500
            )
        }
        if YoudaoErrorCodes.rateLimited.contains(errorCode) {
            return TranslationEngineError.makeRateLimited(
                engine: "Youdao Translate",
                domain: "YoudaoTranslator",
                detail: detail,
                code: 500
            )
        }
        if YoudaoErrorCodes.unsupportedLanguage.contains(errorCode) {
            return TranslationEngineError.makeUnsupportedLanguage(
                engine: "Youdao Translate",
                domain: "YoudaoTranslator",
                detail: detail,
                code: 500
            )
        }
        return TranslationEngineError.makeInvalidResponse(
            engine: "Youdao Translate",
            domain: "YoudaoTranslator",
            detail: detail,
            code: 500
        )
    }

    nonisolated static func youdaoCodeDescription(_ errorCode: String) -> String {
        switch errorCode {
        case "108": "invalid App ID. Check the App ID & Key in Settings → Translation."
        case "110": "the App ID has no access to this service. Enable Youdao translation in the Youdao console."
        case "111", "112": "the developer account is invalid. Check the App ID & Key in Settings → Translation."
        case "202": "signature verification failed. Re-enter the App Key in Settings → Translation."
        case "203": "this IP address is not allowed to use the App ID."
        case "207": "replayed request."
        case "310": "the account is not enabled for this language pair."
        case "113": "the text to translate was empty."
        case "411", "412": "request frequency limited."
        case "501", "502": "unsupported language pair."
        case "0": "no error."
        default: "unexpected error."
        }
    }

    public nonisolated static func signInput(for text: String) -> String {
        let nsText = text as NSString
        let length = nsText.length
        if length <= 20 {
            return text
        }
        let prefix = nsText.substring(to: 10)
        let suffix = nsText.substring(from: length - 10)
        return "\(prefix)\(length)\(suffix)"
    }

    public nonisolated static func calculateSign(appId: String, text: String, salt: String, curtime: String, appKey: String) -> String {
        let qInput = signInput(for: text)
        let signStr = appId + qInput + salt + curtime + appKey
        return sha256(signStr)
    }

    private nonisolated static func sha256(_ string: String) -> String {
        let inputData = Data(string.utf8)
        let hashed = SHA256.hash(data: inputData)
        return hashed.compactMap { String(format: "%02x", $0) }.joined()
    }

    /// Strict `application/x-www-form-urlencoded` encoding: only RFC 3986 unreserved ASCII characters
    /// are left as-is, so space becomes `%20`, literal `+` becomes `%2B`, and `&`, `=`, `%` are escaped.
    nonisolated static func formURLEncode(_ value: String) -> String {
        let unreserved = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
        return value.addingPercentEncoding(withAllowedCharacters: unreserved) ?? value
    }

    nonisolated static func formURLEncodedBody(_ pairs: [(name: String, value: String)]) -> String {
        pairs
            .map { "\(formURLEncode($0.name))=\(formURLEncode($0.value))" }
            .joined(separator: "&")
    }
}

/// Youdao API error-code tables, kept outside the `@MainActor` translator so the
/// `nonisolated` error mapper can read them.
private enum YoudaoErrorCodes {
    /// The credentials are wrong / not entitled.
    static let credential: Set<String> = [
        "108", // invalid appKey
        "110", // App ID has no access to the service
        "111", // invalid developer account
        "112", // invalid service
        "202", // signature verification failed
        "203", // IP not allowed
        "207", // replayed request
        "310" // account not enabled for the language pair
    ]

    /// Slow down.
    static let rateLimited: Set<String> = [
        "411", // access frequency limited
        "412" // long request frequency limited
    ]

    /// The language pair isn't supported.
    static let unsupportedLanguage: Set<String> = [
        "501", // invalid language pair
        "502" // language not supported
    ]
}
