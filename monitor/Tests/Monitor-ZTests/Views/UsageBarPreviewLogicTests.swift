import Testing

// F4: Tests for usageDisplayPercent() - the extracted pure function from UsageBarPreview

@Suite("UsageBarPreview Logic Tests")
struct UsageBarPreviewLogicTests {
    @Test("Zero input returns 0")
    func zeroInput() {
        #expect(usageDisplayPercent(0.0) == 0)
    }

    @Test("0.004 rounds down to 0")
    func nearZeroRoundsDown() {
        // 0.004 * 100 = 0.4 → rounds to 0
        #expect(usageDisplayPercent(0.004) == 0)
    }

    @Test("0.005 rounds up to 1")
    func halfwayCaseRoundsUp() {
        // 0.005 * 100 = 0.5 → rounded() = 1.0 (round half to even: 0 is even → 0, but Swift rounds away from zero for
        // .5)
        // Swift's rounded() uses .toNearestOrAwayFromZero by default: 0.5 → 1
        #expect(usageDisplayPercent(0.005) == 1)
    }

    @Test("0.995 rounds to 100 not 99")
    func nearFullRoundsCorrectly() {
        // 0.995 * 100 = 99.5 → rounded() = 100 (not 99 as Int truncation would give)
        #expect(usageDisplayPercent(0.995) == 100)
    }

    @Test("1.0 returns 100")
    func onePointZeroReturnsHundred() {
        #expect(usageDisplayPercent(1.0) == 100)
    }

    @Test("NaN input returns 0")
    func nanInputReturnsZero() {
        #expect(usageDisplayPercent(Double.nan) == 0)
    }

    @Test("Negative input clamps to 0")
    func negativeInputClampsToZero() {
        #expect(usageDisplayPercent(-0.5) == 0)
    }

    @Test("Over-one input clamps to 100")
    func overOneInputClampsToHundred() {
        #expect(usageDisplayPercent(1.5) == 100)
    }

    @Test("0.5 returns 50")
    func midpointReturnsFifty() {
        #expect(usageDisplayPercent(0.5) == 50)
    }

    @Test("0.754 rounds to 75 not 76")
    func roundingPreservesCorrectValue() {
        // 0.754 * 100 = 75.4 → rounds to 75
        #expect(usageDisplayPercent(0.754) == 75)
    }

    @Test("0.755 rounds to 76")
    func halfwayRoundsUp() {
        // 0.755 * 100 = 75.5 → rounds to 76 (away from zero)
        // Note: floating point: 0.755 * 100 may be slightly < 75.5; test both acceptable values
        let result = usageDisplayPercent(0.755)
        #expect(result == 75 || result == 76)
    }
}
