import CryptoKit
import Foundation

@MainActor
public class YoudaoTranslator: TranslationEngine {
    public let name = "Youdao Translate"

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

        // Use the official Youdao Zhiyun API when credentials are configured
        if let appId, !appId.isEmpty, let appKey, !appKey.isEmpty {
            return try await translateOfficial(text: text, from: from, to: to, appId: appId, appKey: appKey)
        } else {
            // Free mode: only supports English-Chinese through the suggest API
            if (from == .english && to == .chinese) || (from == .chinese && to == .english) {
                return try await translateFree(text: text, from: from, to: to)
            } else {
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
        }
    }

    private func translateOfficial(text: String, from: Language, to: Language, appId: String, appKey: String) async throws -> TranslationResult {
        guard let url = URL(string: "https://openapi.youdao.com/api") else {
            throw NSError(domain: "YoudaoTranslator", code: 400, userInfo: [NSLocalizedDescriptionKey: "Invalid URL"])
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")

        let salt = UUID().uuidString
        let curtime = String(Int(Date().timeIntervalSince1970))

        let sign = Self.calculateSign(appId: appId, text: text, salt: salt, curtime: curtime, appKey: appKey)

        var components = URLComponents()
        components.queryItems = [
            URLQueryItem(name: "q", value: text),
            URLQueryItem(name: "from", value: from.youdaoCode),
            URLQueryItem(name: "to", value: to.youdaoCode),
            URLQueryItem(name: "appKey", value: appId),
            URLQueryItem(name: "salt", value: salt),
            URLQueryItem(name: "sign", value: sign),
            URLQueryItem(name: "signType", value: "v3"),
            URLQueryItem(name: "curtime", value: curtime)
        ]

        request.httpBody = components.percentEncodedQuery?.data(using: .utf8)

        let (data, response) = try await session.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 200 else {
            let statusCode = (response as? HTTPURLResponse)?.statusCode ?? -1
            throw NSError(domain: "YoudaoTranslator", code: statusCode, userInfo: [NSLocalizedDescriptionKey: "HTTP error: \(statusCode)"])
        }

        guard let json = try JSONSerialization.jsonObject(with: data, options: []) as? [String: Any] else {
            throw NSError(domain: "YoudaoTranslator", code: 500, userInfo: [NSLocalizedDescriptionKey: "Invalid JSON response"])
        }

        if let errorCode = json["errorCode"] as? String, errorCode != "0" {
            throw NSError(domain: "YoudaoTranslator", code: 500, userInfo: [NSLocalizedDescriptionKey: "Youdao API Error Code: \(errorCode)"])
        }

        guard let translations = json["translation"] as? [String], let translatedText = translations.first else {
            throw NSError(domain: "YoudaoTranslator", code: 500, userInfo: [NSLocalizedDescriptionKey: "No translation found in response"])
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
        guard var components = URLComponents(string: "https://dict.youdao.com/suggest") else {
            throw NSError(domain: "YoudaoTranslator", code: 400, userInfo: [NSLocalizedDescriptionKey: "Invalid base URL"])
        }
        components.queryItems = [
            URLQueryItem(name: "q", value: text),
            URLQueryItem(name: "num", value: "1"),
            URLQueryItem(name: "doctype", value: "json")
        ]

        guard let url = components.url else {
            throw NSError(domain: "YoudaoTranslator", code: 400, userInfo: [NSLocalizedDescriptionKey: "Invalid URL"])
        }

        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        request.httpMethod = "GET"
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await session.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 200 else {
            let statusCode = (response as? HTTPURLResponse)?.statusCode ?? -1
            throw NSError(domain: "YoudaoTranslator", code: statusCode, userInfo: [NSLocalizedDescriptionKey: "HTTP error: \(statusCode)"])
        }

        guard let json = try JSONSerialization.jsonObject(with: data, options: []) as? [String: Any],
              let dataDict = json["data"] as? [String: Any],
              let entries = dataDict["entries"] as? [[String: Any]],
              let firstEntry = entries.first,
              let explain = firstEntry["explain"] as? String
        else {
            // If explain is not found, fallback to source text or return custom error
            throw NSError(domain: "YoudaoTranslator", code: 404, userInfo: [NSLocalizedDescriptionKey: "No dictionary entries found for query"])
        }

        return TranslationResult(
            text: explain,
            sourceText: text,
            sourceLanguage: from,
            targetLanguage: to,
            engineName: name + " (Suggest)"
        )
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
}
