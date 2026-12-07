import AppKit

final class TextMeasurementCache: @unchecked Sendable {
    static let shared = TextMeasurementCache()
    private let cache = NSCache<NSString, NSNumber>()
    private let lock = NSLock()
    private(set) var hitCount = 0
    private(set) var missCount = 0

    init() {
        cache.countLimit = 1000
    }

    func width(for text: String, font: NSFont, measure: (String, NSFont) -> CGFloat) -> CGFloat {
        let key = "\(font.fontName)_\(font.pointSize)_\(text)" as NSString
        if let cached = cache.object(forKey: key) {
            lock.lock()
            hitCount += 1
            lock.unlock()
            return CGFloat(cached.doubleValue)
        }
        let measured = measure(text, font)
        cache.setObject(NSNumber(value: Double(measured)), forKey: key)
        lock.lock()
        missCount += 1
        lock.unlock()
        return measured
    }

    func resetForTesting() {
        cache.removeAllObjects()
        lock.lock()
        hitCount = 0
        missCount = 0
        lock.unlock()
    }
}

struct TranslationPanelSizer {
    let showOnlyTranslation: Bool
    let hasAccessibilityAccess: Bool
    let sourceText: String
    let translatedText: String
    let errorMessage: String?

    func sourceSectionHeight(for size: CGSize) -> CGFloat {
        if showOnlyTranslation {
            return 0
        }

        let textWidth = max(180, size.width - 36)
        let ideal = sectionHeight(
            for: sourceText.isEmpty ? " " : sourceText,
            textWidth: textWidth,
            minHeight: 72,
            maxHeight: max(92, size.height * 0.58)
        )
        let reservedTargetHeight: CGFloat = 78
        let availableForSource = max(72, size.height - reservedTargetHeight)
        return min(ideal, availableForSource)
    }

    func preferredPanelWidth(in visibleFrame: NSRect) -> CGFloat {
        let lines = [sourceText, translatedText, errorMessage ?? ""]
            .flatMap { $0.components(separatedBy: .newlines) }
            .prefix(200)

        let longestLine = lines
            .map { measuredTextWidth($0, font: .systemFont(ofSize: 12)) }
            .max() ?? 0

        let maxWidth = min(760, visibleFrame.width - 32)
        let contentWidth = longestLine + 72
        return min(max(320, contentWidth), maxWidth)
    }

    func preferredPanelHeight(for width: CGFloat, in visibleFrame: NSRect) -> CGFloat {
        let textWidth = max(180, width - 40)
        let sourceHeight: CGFloat = if showOnlyTranslation {
            0
        } else {
            sectionHeight(
                for: sourceText.isEmpty ? " " : sourceText,
                textWidth: textWidth,
                minHeight: 72,
                maxHeight: min(260, visibleFrame.height * 0.34)
            )
        }

        let targetText = [errorMessage, translatedText.isEmpty ? L10n.string("panel.target.waiting") : translatedText]
            .compactMap(\.self)
            .joined(separator: "\n")
        let targetHeight = sectionHeight(
            for: targetText,
            textWidth: textWidth,
            minHeight: 72,
            maxHeight: min(420, visibleFrame.height * 0.48)
        )

        let chromeHeight: CGFloat = hasAccessibilityAccess ? 62 : 104
        let spacing: CGFloat = showOnlyTranslation ? 0 : 8
        let desiredHeight = chromeHeight + sourceHeight + spacing + targetHeight
        let maxHeight = visibleFrame.height - 32
        let minHeight: CGFloat = showOnlyTranslation ? 140 : 220
        return min(max(minHeight, desiredHeight), maxHeight)
    }

    private func sectionHeight(for text: String, textWidth: CGFloat, minHeight: CGFloat, maxHeight: CGFloat) -> CGFloat {
        let measured = measuredTextHeight(text, width: textWidth, font: .systemFont(ofSize: 12)) + 38
        return min(max(minHeight, measured), maxHeight)
    }

    private func measuredTextHeight(_ text: String, width: CGFloat, font: NSFont) -> CGFloat {
        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.lineBreakMode = .byWordWrapping
        let bounds = (text as NSString).boundingRect(
            with: CGSize(width: width, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: [
                .font: font,
                .paragraphStyle: paragraphStyle
            ]
        )
        return ceil(bounds.height)
    }

    private func measuredTextWidth(_ text: String, font: NSFont) -> CGFloat {
        TextMeasurementCache.shared.width(for: text, font: font) { text, font in
            let bounds = (text as NSString).boundingRect(
                with: CGSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude),
                options: [.usesLineFragmentOrigin, .usesFontLeading],
                attributes: [.font: font]
            )
            return ceil(bounds.width)
        }
    }
}
