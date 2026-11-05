import AppKit
@testable import TranslatZ
import XCTest

final class TranslationPanelSizerTests: XCTestCase {
    private let visibleFrame = NSRect(x: 0, y: 0, width: 1440, height: 900)

    func testPreferredPanelWidthMinimumClampingForShortText() {
        let sizer = TranslationPanelSizer(
            showOnlyTranslation: false,
            hasAccessibilityAccess: true,
            sourceText: "Hi",
            translatedText: "Xin chào",
            errorMessage: nil
        )

        let width = sizer.preferredPanelWidth(in: visibleFrame)
        XCTAssertEqual(width, 320, "Short text should be clamped to the minimum panel width of 320")
    }

    func testPreferredPanelWidthForMediumText() {
        let sizer = TranslationPanelSizer(
            showOnlyTranslation: false,
            hasAccessibilityAccess: true,
            sourceText: "This is a moderately long sentence for characterization testing purposes.",
            translatedText: "Đây là một câu có độ dài vừa phải để kiểm tra kích thước bảng dịch.",
            errorMessage: nil
        )

        let width = sizer.preferredPanelWidth(in: visibleFrame)
        XCTAssertGreaterThan(width, 320)
        XCTAssertLessThanOrEqual(width, 760)
    }

    func testPreferredPanelWidthMeasuresAtMostFirst200Lines() {
        var lines = Array(repeating: "short", count: 200)
        let hugeLine = String(repeating: "very long line exceeding width ", count: 50)
        lines.append(hugeLine)
        let sourceText = lines.joined(separator: "\n")

        let sizer = TranslationPanelSizer(
            showOnlyTranslation: false,
            hasAccessibilityAccess: true,
            sourceText: sourceText,
            translatedText: "",
            errorMessage: nil
        )

        let width = sizer.preferredPanelWidth(in: visibleFrame)
        // If line 201 was measured, width would be 760.
        // Because at most the first 200 lines are measured, line 201 is excluded, so width is 320.
        XCTAssertEqual(width, 320, "Lines beyond line 200 must not be measured")
    }

    func testPreferredPanelWidthCachesMeasurements() {
        TextMeasurementCache.shared.resetForTesting()

        let text = "Line to cache for measurement verification"
        let sizer = TranslationPanelSizer(
            showOnlyTranslation: false,
            hasAccessibilityAccess: true,
            sourceText: text,
            translatedText: "",
            errorMessage: nil
        )

        let firstWidth = sizer.preferredPanelWidth(in: visibleFrame)
        let initialHits = TextMeasurementCache.shared.hitCount
        let initialMisses = TextMeasurementCache.shared.missCount

        let secondWidth = sizer.preferredPanelWidth(in: visibleFrame)
        XCTAssertEqual(firstWidth, secondWidth)
        XCTAssertGreaterThan(TextMeasurementCache.shared.hitCount, initialHits, "Subsequent measurement of the same text must hit the cache")
        XCTAssertEqual(TextMeasurementCache.shared.missCount, initialMisses, "No additional cache misses should occur for cached text")
    }

    func testPreferredPanelHeightCalculations() {
        let sizer = TranslationPanelSizer(
            showOnlyTranslation: false,
            hasAccessibilityAccess: true,
            sourceText: "Hello",
            translatedText: "Xin chào",
            errorMessage: nil
        )

        let height = sizer.preferredPanelHeight(for: 400, in: visibleFrame)
        XCTAssertGreaterThanOrEqual(height, 220)
        XCTAssertLessThanOrEqual(height, visibleFrame.height - 32)

        let translationOnlySizer = TranslationPanelSizer(
            showOnlyTranslation: true,
            hasAccessibilityAccess: true,
            sourceText: "Hello",
            translatedText: "Xin chào",
            errorMessage: nil
        )
        let onlyHeight = translationOnlySizer.preferredPanelHeight(for: 400, in: visibleFrame)
        XCTAssertGreaterThanOrEqual(onlyHeight, 140)
        XCTAssertLessThan(onlyHeight, height)
    }

    func testSourceSectionHeight() {
        let sizer = TranslationPanelSizer(
            showOnlyTranslation: false,
            hasAccessibilityAccess: true,
            sourceText: "Some text",
            translatedText: "Dịch",
            errorMessage: nil
        )
        let height = sizer.sourceSectionHeight(for: CGSize(width: 400, height: 300))
        XCTAssertGreaterThanOrEqual(height, 72)

        let translationOnlySizer = TranslationPanelSizer(
            showOnlyTranslation: true,
            hasAccessibilityAccess: true,
            sourceText: "Some text",
            translatedText: "Dịch",
            errorMessage: nil
        )
        XCTAssertEqual(translationOnlySizer.sourceSectionHeight(for: CGSize(width: 400, height: 300)), 0)
    }
}
