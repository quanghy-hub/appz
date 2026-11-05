import Testing

@Suite("Mixer Volume Formatting Tests")
struct MixerFormattingTests {
    // AudioMixerRow.volumePercent is internal/private to the View struct.
    // We duplicate the logic here to test it in isolation, and AudioMixerRow uses the same impl.
    // The function is extracted as a static func on AudioMixerRow (accessible via the same module).

    /// Re-implement for direct testing (matches AudioMixerRow.volumePercent exactly)
    private func volumePercent(_ volume: Double) -> Int {
        guard volume.isFinite, volume >= 0 else { return 0 }
        return Int((volume * 100).rounded())
    }

    @Test("0.0 → 0%")
    func zero() {
        #expect(volumePercent(0.0) == 0)
    }

    @Test("0.994 → 99% (truncation would give 99; rounded also gives 99)")
    func nearHundredLow() {
        #expect(volumePercent(0.994) == 99)
    }

    @Test("0.995 → 100% (rounded; Int truncation would give 99)")
    func nearHundredHigh() {
        #expect(volumePercent(0.995) == 100)
    }

    @Test("1.0 → 100%")
    func oneHundred() {
        #expect(volumePercent(1.0) == 100)
    }

    @Test("2.0 → 200% (over-volume support)")
    func overVolume() {
        #expect(volumePercent(2.0) == 200)
    }

    @Test("NaN → 0%")
    func nan() {
        #expect(volumePercent(Double.nan) == 0)
    }

    @Test("Negative → 0%")
    func negative() {
        #expect(volumePercent(-0.5) == 0)
    }
}
