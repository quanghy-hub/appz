import Foundation
import Testing

@Suite("PathFormatter")
struct PathFormatterTests {
    @Test func simplePathIsQuoted() {
        #expect(PathFormatter.shellQuoted("/usr/local/bin") == "'/usr/local/bin'")
    }

    @Test func pathWithSpacesIsQuoted() {
        #expect(PathFormatter.shellQuoted("/Users/huy/My Documents") == "'/Users/huy/My Documents'")
    }

    @Test func pathWithSingleQuoteIsEscaped() {
        // /Users/huy/it's → '/Users/huy/it'\''s'
        #expect(PathFormatter.shellQuoted("/Users/huy/it's") == "'/Users/huy/it'\\''s'")
    }

    @Test func pathWithDollarSignIsQuoted() {
        #expect(PathFormatter.shellQuoted("/home/$USER/data") == "'/home/$USER/data'")
    }

    @Test func pathWithBackticksIsQuoted() {
        #expect(PathFormatter.shellQuoted("/tmp/`cmd`") == "'/tmp/`cmd`'")
    }

    @Test func unicodePathIsQuoted() {
        #expect(PathFormatter.shellQuoted("/Users/huy/Tài liệu") == "'/Users/huy/Tài liệu'")
    }

    @Test func emptyStringIsDoubleQuotedEmpty() {
        #expect(PathFormatter.shellQuoted("") == "''")
    }

    @Test func pathWithMultipleSingleQuotes() {
        #expect(PathFormatter.shellQuoted("a'b'c") == "'a'\\''b'\\''c'")
    }

    @Test func pathWithNoSpecialCharsIsStillQuoted() {
        // Even a plain path with no special characters is wrapped in quotes
        let result = PathFormatter.shellQuoted("/tmp/plain")
        #expect(result.hasPrefix("'"))
        #expect(result.hasSuffix("'"))
        #expect(result == "'/tmp/plain'")
    }
}
