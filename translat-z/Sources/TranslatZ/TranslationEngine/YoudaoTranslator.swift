import CryptoKit
import Foundation

@MainActor
public class YoudaoTranslator: TranslationEngine {
    public let name = "Youdao Translate"

    // Credentials for Youdao Zhiyun (optional)
    private var appId: String?
    private var appKey: String?

    public init(appId: String? = nil, appKey: String? = nil) {
        self.appId = appId
        self.appKey = appKey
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
                let google = GoogleTranslator()
                let googleResult = try await google.translate(text: text, from: from, to: to)

                let notice = "\n\n(Free Youdao does not support English-Vietnamese, so Google was used automatically. "
                    + "Add an App ID & Key in Settings to use Youdao.)"

                return TranslationResult(
                    id: googleResult.id,
                    text: googleResult.text + notice,
                    sourceText: text,
                    sourceLanguage: from,
                    targetLanguage: to,
                    engineName: name + " (Google Fallback)"
                )
            }
        }
    }

    private func translateOfficial(text: String, from: Language, to: Language, appId: String, appKey: String) async throws -> TranslationResult {
        guard let url = URL(string: "https://openapi.youdao.com/api") else {
            throw NSError(domain: "YoudaoTranslator", code: 400, userInfo: [NSLocalizedDescriptionKey: "Invalid URL"])
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")

        let salt = UUID().uuidString
        let curtime = String(Int(Date().timeIntervalSince1970))

        // input = q.prefix(10) + q.count + q.suffix(10) if length > 20, else q
        let qInput: String
        if text.count <= 20 {
            qInput = text
        } else {
            let prefix = String(text.prefix(10))
            let suffix = String(text.suffix(10))
            qInput = "\(prefix)\(text.count)\(suffix)"
        }

        let signStr = appId + qInput + salt + curtime + appKey
        let sign = sha256(signStr)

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

        let (data, response) = try await URLSession.shared.data(for: request)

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
        request.httpMethod = "GET"
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await URLSession.shared.data(for: request)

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

    private func sha256(_ string: String) -> String {
        let inputData = Data(string.utf8)
        let hashed = SHA256.hash(data: inputData)
        return hashed.compactMap { String(format: "%02x", $0) }.joined()
    }
}
