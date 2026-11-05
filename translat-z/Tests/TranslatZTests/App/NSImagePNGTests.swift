@testable import TranslatZ
import XCTest

final class NSImagePNGTests: XCTestCase {
    func testPNGDataFromBitmap() {
        let size = NSSize(width: 10, height: 10)
        let image = NSImage(size: size)
        image.lockFocus()
        NSColor.red.setFill()
        NSRect(origin: .zero, size: size).fill()
        image.unlockFocus()

        guard let data = image.pngData else {
            XCTFail("pngData was nil")
            return
        }

        let roundTrip = NSImage(data: data)
        XCTAssertNotNil(roundTrip)
        XCTAssertEqual(roundTrip?.size.width, 10)
        XCTAssertEqual(roundTrip?.size.height, 10)
    }
}
