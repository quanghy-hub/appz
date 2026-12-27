import ApplicationServices
import Foundation
import Testing

@Suite("TextInserter pure logic")
struct TextInserterPureTests {
    // MARK: - normalizedForVerify

    @Test("normalizedForVerify maps smart quotes, dashes, and ellipsis to ASCII")
    func normalizesSmartPunctuation() {
        let input = "\u{201C}Hello\u{201D} \u{2018}world\u{2019} \u{2013} test \u{2014} end\u{2026}"
        #expect(TextInserter.normalizedForVerify(input) == "\"Hello\" 'world' - test - end...")
    }

    // MARK: - unverifiableMatches

    @Test("unverifiableMatches accepts exact and smart-punctuation normalized matches")
    func unverifiableMatchesNormalized() {
        #expect(TextInserter.unverifiableMatches("hello world", in: "prefix hello world suffix"))
        #expect(TextInserter.unverifiableMatches("\"hello\" - test...", in: "say \u{201C}hello\u{201D} \u{2014} test\u{2026}"))
        #expect(!TextInserter.unverifiableMatches("hello world", in: "something else"))
    }

    @Test("unverifiableMatches rejects empty or whitespace-only text")
    func unverifiableMatchesRejectsBlank() {
        #expect(!TextInserter.unverifiableMatches("", in: "abc"))
        #expect(!TextInserter.unverifiableMatches("   \n\t  ", in: "abc   \n\t  def"))
    }

    // MARK: - expectedAfterInsert

    @Test("expectedAfterInsert inserts text and places caret after insertion")
    func expectedAfterInsertReplacesSelection() {
        let result = TextInserter.expectedAfterInsert(
            snapshotValue: "Hello world" as NSString,
            snapshotRange: CFRange(location: 6, length: 5),
            inserting: "Swift"
        )
        #expect((result.value as String) == "Hello Swift")
        #expect(result.range.location == 11)
        #expect(result.range.length == 0)
    }

    @Test("expectedAfterInsert handles UTF-16 emoji length accurately")
    func expectedAfterInsertHandlesEmoji() {
        let result = TextInserter.expectedAfterInsert(
            snapshotValue: "a b" as NSString,
            snapshotRange: CFRange(location: 2, length: 0),
            inserting: "😀"
        )
        #expect((result.value as String) == "a 😀b")
        #expect(result.range.location == 4)
    }

    // MARK: - contextJoinAdjusted

    @Test("contextJoinAdjusted strips leading spaces at start or after whitespace/punctuation")
    func contextJoinStripsAtBoundaries() {
        #expect(TextInserter.contextJoinAdjusted("  hello", value: "" as NSString, range: CFRange(location: 0, length: 0)) == "hello")
        #expect(TextInserter.contextJoinAdjusted(" hello", value: "abc " as NSString, range: CFRange(location: 4, length: 0)) == "hello")
        #expect(TextInserter.contextJoinAdjusted(" hello", value: "abc\n" as NSString, range: CFRange(location: 4, length: 0)) == "hello")
        #expect(TextInserter.contextJoinAdjusted(" hello", value: "Done." as NSString, range: CFRange(location: 5, length: 0)) == "hello")
        #expect(TextInserter.contextJoinAdjusted(", world", value: "Hello" as NSString, range: CFRange(location: 5, length: 0)) == ", world")
    }

    @Test("contextJoinAdjusted inserts a single space between adjacent words")
    func contextJoinAddsSpaceBetweenWords() {
        #expect(TextInserter.contextJoinAdjusted("world", value: "Hello" as NSString, range: CFRange(location: 5, length: 0)) == " world")
        #expect(TextInserter.contextJoinAdjusted("   world", value: "Hello" as NSString, range: CFRange(location: 5, length: 0)) == " world")
    }

    // MARK: - previousCharacter & escapedPrevLabel

    @Test("previousCharacter handles bounds and escaping")
    func previousCharacterAndEscaping() {
        #expect(TextInserter.previousCharacter(in: "hi" as NSString, range: CFRange(location: 0, length: 0)) == nil)
        #expect(TextInserter.previousCharacter(in: "hi" as NSString, range: CFRange(location: 2, length: 0)) == "i")
        #expect(TextInserter.escapedPrevLabel("\n") == "\\n")
        #expect(TextInserter.escapedPrevLabel("\t") == "\\t")
        #expect(TextInserter.escapedPrevLabel("a") == "a")
    }

    // MARK: - classifyVerify

    @Test("classifyVerify distinguishes confirmed, normalized, anywhere, stillInitial, and mismatch")
    func classifyVerifyCases() {
        #expect(TextInserter.classifyVerify(.init(
            snapshotValue: "Hello world" as NSString,
            snapshotRange: CFRange(location: 11, length: 0),
            baselineValue: "Hello " as NSString,
            baselineRange: CFRange(location: 6, length: 0),
            expectedValue: "Hello world" as NSString,
            expectedRange: CFRange(location: 11, length: 0),
            insertedText: "world"
        )) == .confirmed)

        #expect(TextInserter.classifyVerify(.init(
            snapshotValue: "Say \u{201C}hi\u{201D}" as NSString,
            snapshotRange: CFRange(location: 8, length: 0),
            baselineValue: "Say " as NSString,
            baselineRange: CFRange(location: 4, length: 0),
            expectedValue: "Say \"hi\"" as NSString,
            expectedRange: CFRange(location: 8, length: 0),
            insertedText: "\"hi\""
        )) == .containsNormalized)

        #expect(TextInserter.classifyVerify(.init(
            snapshotValue: "XX prepended world YY" as NSString,
            snapshotRange: CFRange(location: 2, length: 0),
            baselineValue: "XX " as NSString,
            baselineRange: CFRange(location: 3, length: 0),
            expectedValue: "XX world" as NSString,
            expectedRange: CFRange(location: 8, length: 0),
            insertedText: "world"
        )) == .containsAnywhere)

        #expect(TextInserter.classifyVerify(.init(
            snapshotValue: "Hello " as NSString,
            snapshotRange: CFRange(location: 6, length: 0),
            baselineValue: "Hello " as NSString,
            baselineRange: CFRange(location: 6, length: 0),
            expectedValue: "Hello world" as NSString,
            expectedRange: CFRange(location: 11, length: 0),
            insertedText: "world"
        )) == .stillInitial)

        #expect(TextInserter.classifyVerify(.init(
            snapshotValue: "Totally different" as NSString,
            snapshotRange: CFRange(location: 5, length: 0),
            baselineValue: "Hello " as NSString,
            baselineRange: CFRange(location: 6, length: 0),
            expectedValue: "Hello world" as NSString,
            expectedRange: CFRange(location: 11, length: 0),
            insertedText: "world"
        )) == .mismatch)

        #expect(TextInserter.classifyVerify(.init(
            snapshotValue: "Hello " as NSString,
            snapshotRange: CFRange(location: 6, length: 0),
            baselineValue: "Hello " as NSString,
            baselineRange: CFRange(location: 6, length: 0),
            expectedValue: "Hello " as NSString,
            expectedRange: CFRange(location: 6, length: 0),
            insertedText: "   "
        )) == .stillInitial)
    }

    // MARK: - Stale AXValue verification & bounds safety

    @Test("expectedAfterInsert does not trap when range exceeds stale AXValue length")
    func expectedAfterInsertHandlesStaleRange() {
        let result = TextInserter.expectedAfterInsert(
            snapshotValue: "12345" as NSString,
            snapshotRange: CFRange(location: 29, length: 0),
            inserting: "hello"
        )
        #expect((result.value as String) == "12345")
        #expect(result.range.location == 34)
        #expect(result.range.length == 0)
    }

    @Test("verifyRangeAdvance confirms exact slice or exact range+charCount delta strictly")
    func verifyRangeAdvanceCases() {
        // Exact slice match via AXStringForRange confirms even without charCount.
        #expect(TextInserter.verifyRangeAdvance(.init(
            baselineRange: CFRange(location: 29, length: 0),
            baselineCharCount: nil,
            afterRange: CFRange(location: 73, length: 0),
            afterCharCount: nil,
            insertedText: "hello world",
            sliceText: "hello world"
        )) == .confirmed)

        // Both range and charCount advance by exact UTF-16 length (including replacing selection).
        #expect(TextInserter.verifyRangeAdvance(.init(
            baselineRange: CFRange(location: 29, length: 0),
            baselineCharCount: 29,
            afterRange: CFRange(location: 39, length: 0),
            afterCharCount: 39,
            insertedText: "Thank you.",
            sliceText: nil
        )) == .confirmed)

        #expect(TextInserter.verifyRangeAdvance(.init(
            baselineRange: CFRange(location: 10, length: 4),
            baselineCharCount: 20,
            afterRange: CFRange(location: 15, length: 0),
            afterCharCount: 21,
            insertedText: "Swift",
            sliceText: nil
        )) == .confirmed)

        // Arrow key moves caret without changing charCount -> NOT confirmed.
        #expect(TextInserter.verifyRangeAdvance(.init(
            baselineRange: CFRange(location: 29, length: 0),
            baselineCharCount: 29,
            afterRange: CFRange(location: 39, length: 0),
            afterCharCount: 29,
            insertedText: "Thank you.",
            sliceText: nil
        )) == .mismatch)

        // Neither range nor charCount changed -> stillInitial.
        #expect(TextInserter.verifyRangeAdvance(.init(
            baselineRange: CFRange(location: 29, length: 0),
            baselineCharCount: 29,
            afterRange: CFRange(location: 29, length: 0),
            afterCharCount: 29,
            insertedText: "Thank you.",
            sliceText: nil
        )) == .stillInitial)
    }

    // MARK: - AXMenuItemCmdModifiers

    @Test("isCmdOnlyMenuModifier accepts only kAXMenuItemModifierNone (0) and rejects Shift/Opt/Ctrl/NoCmd/CGEventFlags")
    func menuModifierValidation() {
        #expect(TextInserter.isCmdOnlyMenuModifier(0))
        #expect(!TextInserter.isCmdOnlyMenuModifier(UInt64(AXMenuItemModifiers.shift.rawValue)))
        #expect(!TextInserter.isCmdOnlyMenuModifier(UInt64(AXMenuItemModifiers.option.rawValue)))
        #expect(!TextInserter.isCmdOnlyMenuModifier(UInt64(AXMenuItemModifiers.control.rawValue)))
        #expect(!TextInserter.isCmdOnlyMenuModifier(UInt64(AXMenuItemModifiers.noCommand.rawValue)))
        #expect(!TextInserter.isCmdOnlyMenuModifier(CGEventFlags.maskCommand.rawValue))
    }
}
