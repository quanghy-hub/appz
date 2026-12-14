import Foundation

/// The one scoring implementation shared by `AppMatcher` and `FolderMatcher`:
/// exact (1000) > prefix (800) > word initials (600) > later-word prefix (500)
/// > contains (300) > all-tokens-matched (200) > subsequence (100).
public enum SearchScoring {
    @inline(__always)
    public static func isWordSeparator(_ character: Character) -> Bool {
        character == " " || character == "-" || character == "_" || character == "." || character == "/"
    }

    /// Splits `text` into words on space, `-`, `_`, `.` and `/`.
    public static func words(of text: String) -> [Substring] {
        text.split { isWordSeparator($0) }
    }

    /// First character of every word in `text`, concatenated.
    public static func initials(of text: String) -> String {
        String(words(of: text).compactMap(\.first))
    }

    /// Scores `needle` (already normalized) against `text` (already normalized),
    /// using precomputed word `initials` of `text`.
    @inline(__always)
    public static func score(needle: String, text: String, initials: String) -> Int {
        if text == needle {
            return 1000
        }
        if text.hasPrefix(needle) {
            return 800
        }
        if initials.hasPrefix(needle) {
            return 600
        }
        // A first-word prefix match was already handled by the prefix tier above, and a
        // needle containing a separator can never prefix-match a single word, so only
        // subsequent words need checking here.
        let needleHasWordSeparator = needle.contains(where: isWordSeparator)
        if !needleHasWordSeparator, anySubsequentWordHasPrefix(needle, in: text) {
            return 500
        }
        if text.contains(needle) {
            return 300
        }
        if allTokensMatched(needle: needle, text: text) {
            return 200
        }
        return isSubsequence(needle, of: text) ? 100 : 0
    }

    /// Multi-word needles whose every token appears somewhere in `text` (any order),
    /// e.g. "studio visual" against "visual studio code". Below `contains`, above subsequence.
    static func allTokensMatched(needle: String, text: String) -> Bool {
        let tokens = words(of: needle)
        guard tokens.count > 1 else { return false }
        return tokens.allSatisfy { text.contains(String($0)) }
    }

    @inline(__always)
    static func anySubsequentWordHasPrefix(_ needle: String, in text: String) -> Bool {
        var atWordBoundary = false
        var index = text.startIndex
        while index < text.endIndex {
            let character = text[index]
            if isWordSeparator(character) {
                atWordBoundary = true
                index = text.index(after: index)
            } else {
                if atWordBoundary {
                    if text[index...].hasPrefix(needle) {
                        return true
                    }
                    atWordBoundary = false
                }
                index = text.index(after: index)
            }
        }
        return false
    }

    public static func isSubsequence(_ needle: String, of text: String) -> Bool {
        guard !needle.isEmpty, needle.count <= text.count else { return false }
        var needleIndex = needle.startIndex
        let needleEnd = needle.endIndex
        var target = needle[needleIndex]
        for character in text {
            guard character == target else { continue }
            needleIndex = needle.index(after: needleIndex)
            if needleIndex == needleEnd {
                return true
            }
            target = needle[needleIndex]
        }
        return false
    }
}
