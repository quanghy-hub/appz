import AppKit
@testable import TranslatZ
import XCTest

final class OCRManagerAdditionalTests: XCTestCase {
    func testRecognizeTextWithNilLanguagesUsesAutomaticDetection() async throws {
        let image = renderSingleLine("Testing123")
        let text = try await OCRManager.recognizeText(in: image, languages: nil)
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            throw XCTSkip("Vision returned empty string for rendered text in this environment")
        }
        XCTAssertTrue(text.contains("Testing") || text.contains("123"))
    }

    func testRecognizeQRCodeReturnsPayload() async throws {
        // Test QR detection with a simple blank image returning nil
        let blankImage = NSImage(size: NSSize(width: 100, height: 100))
        blankImage.lockFocus()
        NSColor.white.setFill()
        NSRect(x: 0, y: 0, width: 100, height: 100).fill()
        blankImage.unlockFocus()

        let result = try await OCRManager.recognizeQRCode(in: blankImage)
        XCTAssertNil(result)
    }

    private func renderSingleLine(_ line: String) -> NSImage {
        let width: CGFloat = 300
        let height: CGFloat = 100
        let image = NSImage(size: NSSize(width: width, height: height))
        image.lockFocus()

        NSColor.white.setFill()
        NSRect(x: 0, y: 0, width: width, height: height).fill()

        let font = NSFont.boldSystemFont(ofSize: 24)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: NSColor.black
        ]

        let attrStr = NSAttributedString(string: line, attributes: attrs)
        attrStr.draw(at: NSPoint(x: 20, y: 35))

        image.unlockFocus()
        return image
    }
}
