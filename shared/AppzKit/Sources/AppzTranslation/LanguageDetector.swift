import Foundation
import NaturalLanguage

public struct LanguageDetector: Sendable {
    private static let vietnameseDiacriticsPattern = "[àáảãạăắằẳẵặâấầẩẫậèéẻẽẹêếềểễệđìíỉĩịòóỏõọôốồổỗộơớờởỡợùúủũụưứừửữựỳýỷỹỵ"
        + "ÀÁẢÃẠĂẮẰẲẴẶÂẤẦẨẪẬÈÉẺẼẸÊẾỀỂỄỆĐÌÍỈĨỊÒÓỎÕỌÔỐỒỔỖỘƠỚỜỞỠỢÙÚỦŨỤƯỨỪỬỮỰỲÝỶỸỴ]"

    private static let lettersCharset = CharacterSet.letters
    private static let vietnameseDiacriticsRegex = try? NSRegularExpression(pattern: vietnameseDiacriticsPattern)
    /// One recognizer reused for every lookup (guarded by `recognizerLock`); creating an
    /// `NLLanguageRecognizer` per call dominated the cost of short-string detection.
    private static let recognizerLock = NSLock()
    // Access is serialized by `recognizerLock` above.
    private nonisolated(unsafe) static let sharedRecognizer = NLLanguageRecognizer()

    private static func dominantLanguageCode(in text: String) -> String? {
        recognizerLock.lock()
        defer { recognizerLock.unlock() }
        sharedRecognizer.reset()
        sharedRecognizer.processString(text)
        return sharedRecognizer.dominantLanguage?.rawValue
    }

    public init() {}

    /// Detects the language code (e.g. "vi", "en", "zh", "ja", "ko", "fr", "ru", "th", "ar").
    /// Returns nil if empty, whitespace/emoji/punctuation-only, or undetermined.
    public func detectLanguageCode(of text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        // Filter for meaningful linguistic scalars (letters, marks, or ideographs)
        var letterCount = 0
        var kanaCount = 0
        var hangulCount = 0
        var hanCount = 0
        var cyrillicCount = 0
        var arabicCount = 0
        var thaiCount = 0
        var latinCount = 0

        for scalar in trimmed.unicodeScalars {
            let val = scalar.value
            if (0x3040 ... 0x309F).contains(val) || (0x30A0 ... 0x30FF).contains(val) {
                kanaCount += 1
                letterCount += 1
            } else if (0xAC00 ... 0xD7AF).contains(val) || (0x1100 ... 0x11FF).contains(val) || (0x3130 ... 0x318F).contains(val) {
                hangulCount += 1
                letterCount += 1
            } else if (0x4E00 ... 0x9FFF).contains(val) || (0x3400 ... 0x4DBF).contains(val)
                || (0xF900 ... 0xFAFF).contains(val) || (0x20000 ... 0x2A6DF).contains(val)
            {
                hanCount += 1
                letterCount += 1
            } else if (0x0400 ... 0x04FF).contains(val) || (0x0500 ... 0x052F).contains(val) {
                cyrillicCount += 1
                letterCount += 1
            } else if (0x0600 ... 0x06FF).contains(val) || (0x0750 ... 0x077F).contains(val) || (0x08A0 ... 0x08FF).contains(val) {
                arabicCount += 1
                letterCount += 1
            } else if (0x0E00 ... 0x0E7F).contains(val) {
                thaiCount += 1
                letterCount += 1
            } else if Self.lettersCharset.contains(scalar) {
                latinCount += 1
                letterCount += 1
            }
        }

        guard letterCount > 0 else { return nil }

        // Unicode script shortcuts
        if kanaCount > 0 {
            return "ja"
        }
        if hangulCount > 0 {
            return "ko"
        }
        if thaiCount > 0 {
            return "th"
        }
        if arabicCount > 0 {
            return "ar"
        }
        if cyrillicCount > 0, cyrillicCount >= latinCount {
            if let dominant = Self.dominantLanguageCode(in: trimmed), dominant == "ru" || dominant == "uk" || dominant == "bg" {
                return dominant == "ru" ? "ru" : dominant
            }
            return "ru"
        }
        if hanCount > 0, (Double(hanCount) * 2.0) >= Double(latinCount) {
            return "zh"
        }

        // Vietnamese diacritics check for Latin script
        if let regex = Self.vietnameseDiacriticsRegex,
           regex.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex ..< trimmed.endIndex, in: trimmed)) != nil
        {
            return "vi"
        }

        // If Latin text dominates or is present, consult NLLanguageRecognizer
        if let dominant = Self.dominantLanguageCode(in: trimmed) {
            if dominant.starts(with: "zh") {
                return "zh"
            }
            return dominant
        }

        return latinCount > 0 ? "en" : nil
    }

    /// Maps the detected language of `text` to a supported `Language` enum case.
    /// If undetermined or not a case in `Language` (e.g. ja, ko, fr, ru), returns nil.
    public func detectLanguage(of text: String) -> Language? {
        guard let code = detectLanguageCode(of: text) else { return nil }

        switch code {
        case "vi":
            return .vietnamese
        case "en":
            return .english
        case "zh", "zh-Hans", "zh-Hant", "zh-CHS", "zh-CN":
            return .chinese
        default:
            return nil
        }
    }

}
