import AppKit
@testable import TranslatZ
import XCTest

final class OCRManagerTests: XCTestCase {
    func testOCRManagerDownsamplesLargeImages() {
        let image = TestHelpers.makeTestImage(width: 4000, height: 2000)

        let prepared = OCRManager.preparedCGImage(from: image, maxPixelDimension: 1000)

        XCTAssertEqual(prepared?.width, 1000)
        XCTAssertEqual(prepared?.height, 500)
    }
}
