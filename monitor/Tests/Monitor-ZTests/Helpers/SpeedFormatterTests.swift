import Testing

@Suite("SpeedFormatter Tests")
struct SpeedFormatterTests {
    @Test("Auto unit with small values")
    func autoUnitSmallValues() {
        let result = SpeedFormatter.format(upload: 500, download: 800, unit: .auto)
        #expect(result == "500.0B\n800.0B")
    }

    @Test("Auto unit with kilobyte range")
    func autoUnitKilobyteRange() {
        let result = SpeedFormatter.format(upload: 1024, download: 2048, unit: .auto)
        #expect(result == "1.0K\n2.0K")
    }

    @Test("Auto unit with megabyte range")
    func autoUnitMegabyteRange() {
        let result = SpeedFormatter.format(upload: 1024 * 1024, download: 1024 * 1024 * 2.5, unit: .auto)
        #expect(result == "1.0M\n2.5M")
    }

    @Test("Auto unit with gigabyte range")
    func autoUnitGigabyteRange() {
        let result = SpeedFormatter.format(upload: 1024 * 1024 * 1024, download: 1024 * 1024 * 1024 * 1.5, unit: .auto)
        #expect(result == "1.0G\n1.5G")
    }

    @Test("Fixed KB unit")
    func fixedKB() {
        let result = SpeedFormatter.format(upload: 1024, download: 1024 * 5, unit: .kb)
        #expect(result == "1.0\n5.0")
    }

    @Test("Fixed MB unit")
    func fixedMB() {
        let result = SpeedFormatter.format(upload: 1024 * 1024, download: 1024 * 1024 * 10, unit: .mb)
        #expect(result == "1.0\n10.0")
    }

    @Test("Bytes unit")
    func bytes() {
        let result = SpeedFormatter.format(upload: 1500, download: 2500, unit: .bytes)
        #expect(result == "1500.0\n2500.0")
    }

    @Test("Bits unit")
    func bits() {
        let result = SpeedFormatter.format(upload: 100, download: 200, unit: .bits)
        #expect(result == "800.0\n1600.0")
    }

    @Test("Zero values")
    func zeroValues() {
        let result = SpeedFormatter.format(upload: 0, download: 0, unit: .auto)
        #expect(result == "0.0B\n0.0B")
    }

    @Test("Output format is correctly spaced")
    func outputFormat() {
        let result = SpeedFormatter.format(upload: 10, download: 20, unit: .bytes)
        let parts = result.split(separator: "\n")
        #expect(parts.count == 2)
        #expect(parts[0] == "10.0")
        #expect(parts[1] == "20.0")
    }

    // MARK: - F5: Boundary tests for auto mode (upload and download scale independently)

    // F5: 1023 B/s is > 1000, so it divides once: 1023/1024 ≈ 0.999 → "1.0K"
    @Test("Auto unit 1023 divides once to below 1000")
    func autoUnit1023DividesOnce() {
        let result = SpeedFormatter.format(upload: 1023, download: 1023, unit: .auto)
        #expect(result == "1.0K\n1.0K")
    }

    // F5: exactly 1000 B/s is NOT divided (threshold is > 1000, not >= 1000), unit stays "B"
    @Test("Auto unit exactly 1000 does not divide")
    func autoUnitExactly1000DoesNotDivide() {
        let result = SpeedFormatter.format(upload: 1000, download: 1000, unit: .auto)
        #expect(result == "1000.0B\n1000.0B")
    }

    // F5: 1001 B/s crosses threshold → divides once by 1024 → 0.977 → "1.0K"
    @Test("Auto unit 1001 divides once")
    func autoUnit1001DividesOnce() {
        let result = SpeedFormatter.format(upload: 1001, download: 1001, unit: .auto)
        // 1001 / 1024 ≈ 0.977; %.1f rounds to "1.0"; divided once → unit "K"
        #expect(result == "1.0K\n1.0K")
    }

    // F5: 1024 B/s also divides once (> 1000)
    @Test("Auto unit 1024 divides once to 1 KB")
    func autoUnit1024DividesOnce() {
        let result = SpeedFormatter.format(upload: 1024, download: 1024, unit: .auto)
        // 1024 / 1024 = 1.0 → not > 1000, loop ends; divided once → unit "K"
        #expect(result == "1.0K\n1.0K")
    }

    // F5: 1024 * 1024 (exactly 1MB) divides twice → unit "M"
    @Test("Auto unit 1 MB boundary divides twice")
    func autoUnit1MBBoundary() {
        let oneMB: Double = 1024 * 1024
        let result = SpeedFormatter.format(upload: oneMB, download: oneMB, unit: .auto)
        #expect(result == "1.0M\n1.0M")
    }

    // F5: Mixed scales — upload and download land on different effective units.
    // Both values now show their unit letter so the user can distinguish them.
    @Test("Auto unit upload and download show unit letters at different scales")
    func autoUnitMixedScales() {
        // upload = 500 B/s (no division) → "500.0B"
        // download = 2 * 1024 * 1024 B/s → /1024 → /1024 → 2.0 → "2.0M"
        let result = SpeedFormatter.format(upload: 500, download: 2 * 1024 * 1024, unit: .auto)
        let parts = result.split(separator: "\n", maxSplits: 1)
        #expect(parts.count == 2)
        #expect(parts[0] == "500.0B", "Upload should show byte-scale value with 'B' unit")
        #expect(parts[1] == "2.0M", "Download should show megabyte-scale value with 'M' unit")
    }

    // F5: Negative input passes through (no clamping in formatter, just formats the value)
    @Test("Negative input is formatted as-is")
    func negativeInputFormattedAsIs() {
        let result = SpeedFormatter.format(upload: -100, download: -200, unit: .bytes)
        let parts = result.split(separator: "\n")
        #expect(parts.count == 2)
        #expect(parts[0] == "-100.0")
        #expect(parts[1] == "-200.0")
    }

    // F5: Very large values (TB range) divide four times → unit "T"
    @Test("Auto unit huge value divides multiple times")
    func autoUnitHugeValue() {
        let oneTB: Double = 1024 * 1024 * 1024 * 1024
        let result = SpeedFormatter.format(upload: oneTB, download: oneTB, unit: .auto)
        // 1TB → /1024 → 1GB → /1024 → 1MB → /1024 → 1KB → /1024 → 1; divided 4 times → "T"
        #expect(result == "1.0T\n1.0T")
    }

    // F5: Negative auto input does not crash; undivided (negative < 0 ≤ 1000) → appends "B"
    @Test("Negative auto input does not crash and appends B unit")
    func negativeAutoInputDoesNotCrash() {
        let result = SpeedFormatter.format(upload: -100, download: -200, unit: .auto)
        let parts = result.split(separator: "\n", maxSplits: 1)
        #expect(parts.count == 2)
        #expect(parts[0] == "-100.0B")
        #expect(parts[1] == "-200.0B")
    }
}
