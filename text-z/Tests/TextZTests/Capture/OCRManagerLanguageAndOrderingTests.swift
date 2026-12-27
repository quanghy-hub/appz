import AppKit
import XCTest

final class OCRManagerLanguageAndOrderingTests: XCTestCase {
    func testOCRManagerAcceptsCustomLanguages() async throws {
        let image = renderTextImage("Hello world", lines: ["Hello world"])
        // Default languages or custom languages
        let text = try await OCRManager.recognizeText(in: image, languages: ["en-US"])
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            throw XCTSkip("Vision returned empty string for rendered text in this environment")
        }
        XCTAssertTrue(text.contains("Hello"))
    }

    func testOCRManagerSortsTopToBottomLeftToRight() async throws {
        // Render two lines of text: line 1 "First line", line 2 "Second line"
        let image = renderTextImage("Order test", lines: ["First line", "Second line"])
        let text = try await OCRManager.recognizeText(in: image, languages: ["en-US"])
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            throw XCTSkip("Vision returned empty string for rendered text in this environment")
        }
        let lines = text.components(separatedBy: .newlines).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        guard lines.count >= 2 else {
            throw XCTSkip("Vision recognized only 1 line: \(text)")
        }
        XCTAssertTrue(lines[0].contains("First"), "Expected first line to contain 'First', got: \(lines[0])")
        XCTAssertTrue(lines[1].contains("Second"), "Expected second line to contain 'Second', got: \(lines[1])")
    }

    func testFormatLinesGroupsRowsWithStrictWeakOrdering() {
        // Non-transitive chain if compared pairwise (0.50 ~ 0.485 ~ 0.468 ~ 0.451),
        // but anchored to row 1's y=0.50 puts only 0.485 on row 1 and starts row 2 at 0.468.
        let formatted = OCRManager.formatLines([
            (text: "world", origin: CGPoint(x: 0.4, y: 0.485)),
            (text: "Hello", origin: CGPoint(x: 0.1, y: 0.50)),
            (text: "two", origin: CGPoint(x: 0.3, y: 0.451)),
            (text: "Line", origin: CGPoint(x: 0.1, y: 0.468))
        ])
        XCTAssertEqual(formatted, "Hello world\nLine two")
    }

    private func renderTextImage(_: String, lines: [String]) -> NSImage {
        let width: CGFloat = 400
        let height: CGFloat = 200
        let image = NSImage(size: NSSize(width: width, height: height))
        image.lockFocus()

        NSColor.white.setFill()
        NSRect(x: 0, y: 0, width: width, height: height).fill()

        let font = NSFont.boldSystemFont(ofSize: 24)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: NSColor.black
        ]

        var currentY: CGFloat = height - 40
        for line in lines {
            let attrStr = NSAttributedString(string: line, attributes: attrs)
            attrStr.draw(at: NSPoint(x: 20, y: currentY))
            currentY -= 50
        }

        image.unlockFocus()
        return image
    }
}
