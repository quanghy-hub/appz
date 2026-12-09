import XCTest

final class SearchURLBuilderTests: XCTestCase {
    func testQueryWithAllReservedCharactersRoundTrips() throws {
        let query = "a&b+c=d#e"
        let url = try XCTUnwrap(SearchURLBuilder.googleSearchURL(for: query))

        XCTAssertEqual(url.scheme, "https")
        XCTAssertEqual(url.host, "www.google.com")

        let components = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
        let q = components.queryItems?.first(where: { $0.name == "q" })?.value
        XCTAssertEqual(q, query, "The query must round-trip intact through URLComponents")

        let absolute = url.absoluteString
        XCTAssertTrue(absolute.contains("q=a%26b%2Bc%3Dd%23e"), "Reserved characters must be percent-encoded, got \(absolute)")
    }

    func testQueryWithSpacesUsesPercentTwenty() throws {
        let url = try XCTUnwrap(SearchURLBuilder.googleSearchURL(for: "swift language"))
        XCTAssertEqual(url.absoluteString, "https://www.google.com/search?q=swift%20language")
    }

    func testWebURLDetectsHTTPAndHTTPSLinks() {
        XCTAssertEqual(
            SearchURLBuilder.webURL(for: "  https://example.com/path?q=1  ")?.absoluteString,
            "https://example.com/path?q=1"
        )
        XCTAssertEqual(
            SearchURLBuilder.webURL(for: "http://example.com")?.absoluteString,
            "http://example.com"
        )
    }

    func testWebURLRejectsNonLinks() {
        XCTAssertNil(SearchURLBuilder.webURL(for: ""))
        XCTAssertNil(SearchURLBuilder.webURL(for: "swift language"))
        XCTAssertNil(SearchURLBuilder.webURL(for: "example.com"))
        XCTAssertNil(SearchURLBuilder.webURL(for: "mailto:someone@example.com"))
        XCTAssertNil(SearchURLBuilder.webURL(for: "file:///tmp/notes.txt"))
    }
}
