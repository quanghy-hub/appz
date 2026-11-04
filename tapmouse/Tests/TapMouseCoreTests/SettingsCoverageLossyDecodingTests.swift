import Foundation
@testable import TapMouseCore
import XCTest

private struct LossySampleModel: Codable, Equatable {
    var items: [Int]

    enum CodingKeys: String, CodingKey {
        case items
    }

    init(items: [Int]) {
        self.items = items
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        items = container.decodeLossyArray(Int.self, forKey: .items) ?? []
    }
}

final class SettingsCoverageLossyDecodingTests: XCTestCase {
    func testLossyArrayDropsVariousInvalidTypes() throws {
        // Discarded JSON values: bool, null, double, string, array, object
        let json = Data("""
        {
            "items": [
                10,
                null,
                true,
                "not-an-int",
                3.14,
                [1, 2, "nested"],
                {"key": "value", "sub": [false, null]},
                20
            ]
        }
        """.utf8)

        let model = try JSONDecoder().decode(LossySampleModel.self, from: json)
        XCTAssertEqual(model.items, [10, 20])
    }

    func testLossyArrayMissingKeyReturnsNil() throws {
        let json = Data("{}".utf8)
        let model = try JSONDecoder().decode(LossySampleModel.self, from: json)
        XCTAssertEqual(model.items, [])
    }

    func testLossyArrayAllValidItems() throws {
        let json = Data("""
        {
            "items": [1, 2, 3]
        }
        """.utf8)

        let model = try JSONDecoder().decode(LossySampleModel.self, from: json)
        XCTAssertEqual(model.items, [1, 2, 3])
    }
}
