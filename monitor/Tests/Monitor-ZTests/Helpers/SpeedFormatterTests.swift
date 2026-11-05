import Testing

@Suite("SpeedFormatter Tests")
struct SpeedFormatterTests {
    @Test("Auto unit with small values")
    func autoUnitSmallValues() {
        let result = SpeedFormatter.format(upload: 500, download: 800, unit: .auto)
        #expect(result == "500.0\n800.0")
    }

    @Test("Auto unit with kilobyte range")
    func autoUnitKilobyteRange() {
        let result = SpeedFormatter.format(upload: 1024, download: 2048, unit: .auto)
        #expect(result == "1.0\n2.0")
    }

    @Test("Auto unit with megabyte range")
    func autoUnitMegabyteRange() {
        let result = SpeedFormatter.format(upload: 1024 * 1024, download: 1024 * 1024 * 2.5, unit: .auto)
        #expect(result == "1.0\n2.5")
    }

    @Test("Auto unit with gigabyte range")
    func autoUnitGigabyteRange() {
        let result = SpeedFormatter.format(upload: 1024 * 1024 * 1024, download: 1024 * 1024 * 1024 * 1.5, unit: .auto)
        #expect(result == "1.0\n1.5")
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
        #expect(result == "0.0\n0.0")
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

    // F5: 1023 B/s is > 1000, so it divides once: 1023/1024 = 0.999... -> "1.0"
    @Test("Auto unit 1023 divides once to below 1000")
    func autoUnit1023DividesOnce() {
        let result = SpeedFormatter.format(upload: 1023, download: 1023, unit: .auto)
        #expect(result == "1.0\n1.0")
    }

    // F5: exactly 1000 B/s is NOT divided (threshold is > 1000, not >= 1000)
    @Test("Auto unit exactly 1000 does not divide")
    func autoUnitExactly1000DoesNotDivide() {
        let result = SpeedFormatter.format(upload: 1000, download: 1000, unit: .auto)
        #expect(result == "1000.0\n1000.0")
    }

    // F5: 1001 B/s crosses threshold → divides once by 1024 → 0.977...
    @Test("Auto unit 1001 divides once")
    func autoUnit1001DividesOnce() {
        let result = SpeedFormatter.format(upload: 1001, download: 1001, unit: .auto)
        // 1001 / 1024 = 0.977... → "1.0" with %.1f? No: 0.977 rounds to 1.0? No: 0.977 rounds to 1.0 is wrong.
        // 0.977 formatted as %.1f = "1.0"? Let's compute: 0.977 → "1.0"? No: "1.0" needs >= 0.95.
        // 0.977 → "1.0" ✓ (since 0.977 rounds to 1.0 at 1 decimal place: 0.977 → 0.9... wait)
        // %.1f of 0.977: the digit at 1st decimal is 9, 2nd is 7 (≥5) → 1.0
        #expect(result == "1.0\n1.0")
    }

    // F5: 1024 B/s also divides once (> 1000)
    @Test("Auto unit 1024 divides once to 1 KB")
    func autoUnit1024DividesOnce() {
        let result = SpeedFormatter.format(upload: 1024, download: 1024, unit: .auto)
        // 1024 / 1024 = 1.0 → not > 1000, loop ends
        #expect(result == "1.0\n1.0")
    }

    // F5: 1024 * 1024 (exactly 1MB) divides twice
    @Test("Auto unit 1 MB boundary divides twice")
    func autoUnit1MBBoundary() {
        let oneMB: Double = 1024 * 1024
        let result = SpeedFormatter.format(upload: oneMB, download: oneMB, unit: .auto)
        #expect(result == "1.0\n1.0")
    }

    // F5: Mixed scales - upload in KB range, download in MB range
    // This demonstrates F5's concern: upload and download use different effective units in auto mode
    @Test("Auto unit upload and download can land on different effective scales")
    func autoUnitMixedScales() {
        // upload = 500 B/s (stays as 500), download = 2 * 1024 * 1024 B/s (→ 2.0)
        let result = SpeedFormatter.format(upload: 500, download: 2 * 1024 * 1024, unit: .auto)
        let parts = result.split(separator: "\n", maxSplits: 1)
        #expect(parts.count == 2)
        // upload: 500 (< 1000, no division) → "500.0"
        // download: 2*1024*1024=2097152 → /1024=2048 → /1024=2.0 → "2.0"
        #expect(parts[0] == "500.0", "Upload should remain in byte scale")
        #expect(parts[1] == "2.0", "Download should be in MB scale")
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

    // F5: Very large values (TB range)
    @Test("Auto unit huge value divides multiple times")
    func autoUnitHugeValue() {
        let oneTB: Double = 1024 * 1024 * 1024 * 1024
        let result = SpeedFormatter.format(upload: oneTB, download: oneTB, unit: .auto)
        // 1TB / 1024 = 1GB, /1024 = 1MB, /1024 = 1KB, /1024 = 1 → "1.0\n1.0"
        #expect(result == "1.0\n1.0")
    }
}
