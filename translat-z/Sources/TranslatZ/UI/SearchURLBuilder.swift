import Foundation

/// Builds web search URLs through `URLComponents` so query characters such as `&`, `+`, `=` and `#`
/// are percent-encoded instead of being interpreted as query syntax.
enum SearchURLBuilder {
    static let googleSearchBase = "https://www.google.com/search"

    static func googleSearchURL(for query: String) -> URL? {
        guard var components = URLComponents(string: googleSearchBase) else { return nil }
        components.queryItems = [URLQueryItem(name: "q", value: query)]
        // `URLComponents` leaves a literal `+` unescaped inside a query, but search engines decode it as a
        // space. Encode it explicitly so the submitted query matches the user's text.
        components.percentEncodedQuery = components.percentEncodedQuery?
            .replacingOccurrences(of: "+", with: "%2B")
        return components.url
    }
}
