import Testing

// J2d: Tests call the internal free function `mixerVolumePercent` from AudioMixerSectionView.swift
// which is the production implementation used by AudioMixerRow.

@Suite("Mixer Volume Formatting Tests")
struct MixerFormattingTests {
    @Test("0.0 → 0%")
    func zero() {
        #expect(mixerVolumePercent(0.0) == 0)
    }

    @Test("0.994 → 99% (rounded gives 99)")
    func nearHundredLow() {
        #expect(mixerVolumePercent(0.994) == 99)
    }

    @Test("0.995 → 100% (rounded; Int truncation would give 99)")
    func nearHundredHigh() {
        #expect(mixerVolumePercent(0.995) == 100)
    }

    @Test("1.0 → 100%")
    func oneHundred() {
        #expect(mixerVolumePercent(1.0) == 100)
    }

    @Test("2.0 → 200% (over-volume support)")
    func overVolume() {
        #expect(mixerVolumePercent(2.0) == 200)
    }

    @Test("NaN → 0%")
    func nan() {
        #expect(mixerVolumePercent(Double.nan) == 0)
    }

    @Test("Negative → 0%")
    func negative() {
        #expect(mixerVolumePercent(-0.5) == 0)
    }
}
