import Foundation

/// Builds web search URLs through `URLComponents` so query characters such as `&`, `+`, `=` and `#`
/// are percent-encoded instead of being interpreted as query syntax.
public enum SearchURLBuilder {
    public static let googleSearchBase = "https://www.google.com/search"

    public static func googleSearchURL(for query: String) -> URL? {
        guard var components = URLComponents(string: googleSearchBase) else { return nil }
        components.queryItems = [URLQueryItem(name: "q", value: query)]
        // `URLComponents` leaves a literal `+` unescaped inside a query, but search engines decode it as a
        // space. Encode it explicitly so the submitted query matches the user's text.
        components.percentEncodedQuery = components.percentEncodedQuery?
            .replacingOccurrences(of: "+", with: "%2B")
        return components.url
    }

    /// The URL itself when the whole text is a web link, so a row can offer "open link" instead of a
    /// Google search. Only explicit http(s) links count: plain text containing dots stays a search.
    public static func webURL(for text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              url.host?.isEmpty == false
        else { return nil }
        return url
    }
}
