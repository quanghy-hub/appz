@testable import AppzTranslation
import Foundation
import XCTest

final class YoudaoFormEncodingTests: XCTestCase {
    override func tearDown() {
        URLProtocolStub.reset()
        super.tearDown()
    }

    func testFormURLEncodeEscapesSpacePlusAmpersandEqualsAndPercent() {
        XCTAssertEqual(
            YoudaoTranslator.formURLEncode("a b+c&d=e%f"),
            "a%20b%2Bc%26d%3De%25f"
        )
    }

    @MainActor
    func testOfficialBodyEncodesQueryAndSignsRawText() async throws {
        var capturedRequest: URLRequest?
        URLProtocolStub.setHandler { request in
            capturedRequest = request
            let json = """
            {
                "errorCode": "0",
                "translation": ["ok"]
            }
            """
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 200,
                httpVersion: nil,
                headerFields: ["Content-Type": "application/json"]
            )!
            return (response, Data(json.utf8))
        }

        let text = "a + b & c = d % e #tag"
        let appId = "testAppId"
        let appKey = "testAppKey"
        let translator = YoudaoTranslator(appId: appId, appKey: appKey, session: URLProtocolStub.makeSession())

        _ = try await translator.translate(text: text, from: .english, to: .chinese)

        let bodyData = try XCTUnwrap(capturedRequest?.httpBody)
        let body = try XCTUnwrap(String(data: bodyData, encoding: .utf8))

        XCTAssertTrue(body.contains("q=a%20%2B%20b%20%26%20c%20%3D%20d%20%25%20e%20%23tag"), "Body must form-encode the query: \(body)")
        XCTAssertFalse(body.contains("+"), "A literal + must never appear in the form body (it decodes to a space)")

        // The server decodes the body back to the original text, so the signature must be computed over raw text.
        let items = try XCTUnwrap(URLComponents(string: "?" + body)?.queryItems)
        func value(_ name: String) throws -> String {
            try XCTUnwrap(items.first(where: { $0.name == name })?.value, "missing \(name)")
        }

        XCTAssertEqual(try value("q"), text, "q must round-trip through form decoding")
        let expectedSign = try YoudaoTranslator.calculateSign(
            appId: appId,
            text: text,
            salt: value("salt"),
            curtime: value("curtime"),
            appKey: appKey
        )
        XCTAssertEqual(try value("sign"), expectedSign, "sign must be computed over the raw text")
    }
}
