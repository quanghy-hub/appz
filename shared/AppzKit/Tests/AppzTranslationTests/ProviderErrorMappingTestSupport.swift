import AppzTranslation
import Foundation
import XCTest

/// Shared URLProtocol-stub plumbing for the per-provider error-mapping suites.
class ProviderErrorMappingTestCase: XCTestCase {
    var session: URLSession!

    override func setUp() {
        super.setUp()
        session = URLProtocolStub.makeSession()
    }

    override func tearDown() {
        URLProtocolStub.reset()
        session = nil
        super.tearDown()
    }

    func respond(_ status: Int, body: String) -> (URLRequest) throws -> (HTTPURLResponse, Data) {
        { request in
            let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
            return (response, Data(body.utf8))
        }
    }

    func networkFailure(_ code: URLError.Code) -> (URLRequest) throws -> (HTTPURLResponse, Data) {
        { _ in throw URLError(code) }
    }
}
