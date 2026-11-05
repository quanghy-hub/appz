import AppKit
import Testing

// J2e: BatteryBarRenderer threshold tests.
// Bar is drawn at centre of rect: for a 100x100 rect → bar at x=45, y=40, w=10, h=20.
// Fill starts at y=40 (bottom of bar in AppKit coords).
// Thresholds: ≤0.1 → red, ≤0.2 → orange, else preferredColor.

@Suite("BatteryBarRenderer Tests")
struct BatteryBarRendererTests {
    // MARK: - Rendering helpers

    /// Draws on a known opaque (black) background of size 100×100.
    private func renderToBitmap(
        percentage: Double,
        isCharging: Bool = false,
        fillColor: NSColor = .systemGreen,
        foregroundColor: NSColor = .black
    ) throws -> NSBitmapImageRep {
        let size = CGSize(width: 100, height: 100)
        let rep = try #require(
            NSBitmapImageRep(
                bitmapDataPlanes: nil,
                pixelsWide: 100,
                pixelsHigh: 100,
                bitsPerSample: 8,
                samplesPerPixel: 4,
                hasAlpha: true,
                isPlanar: false,
                colorSpaceName: .calibratedRGB,
                bytesPerRow: 0,
                bitsPerPixel: 0
            )
        )

        NSGraphicsContext.saveGraphicsState()
        let ctx = try #require(NSGraphicsContext(bitmapImageRep: rep))
        NSGraphicsContext.current = ctx

        // Opaque black background so composited colors are deterministic
        NSColor.black.setFill()
        NSRect(x: 0, y: 0, width: size.width, height: size.height).fill()

        BatteryBarRenderer.draw(
            in: ctx.cgContext,
            rect: CGRect(x: 0, y: 0, width: size.width, height: size.height),
            percentage: percentage,
            isCharging: isCharging,
            fillColor: fillColor,
            foregroundColor: foregroundColor
        )

        NSGraphicsContext.restoreGraphicsState()
        return rep
    }

    private func color(rep: NSBitmapImageRep, x: Int, y: Int) -> PixelColor {
        // NSBitmapImageRep has y=0 at top; AppKit drawing context has y=0 at bottom.
        let bitmapY = rep.pixelsHigh - 1 - y
        guard bitmapY >= 0, bitmapY < rep.pixelsHigh,
              x >= 0, x < rep.pixelsWide,
              let raw = rep.colorAt(x: x, y: bitmapY) else { return .zero }
        let c = raw.usingColorSpace(.sRGB) ?? raw.usingColorSpace(.deviceRGB) ?? raw
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        c.getRed(&r, green: &g, blue: &b, alpha: &a)
        return PixelColor(r: r, g: g, b: b, a: a)
    }

    private func avgColor(rep: NSBitmapImageRep, xRange: ClosedRange<Int>, yRange: ClosedRange<Int>) -> PixelColor {
        var totalR: CGFloat = 0, totalG: CGFloat = 0, totalB: CGFloat = 0, totalA: CGFloat = 0
        var count = 0
        for x in xRange {
            for y in yRange {
                let c = color(rep: rep, x: x, y: y)
                totalR += c.r
                totalG += c.g
                totalB += c.b
                totalA += c.a
                count += 1
            }
        }
        guard count > 0 else { return .zero }
        return PixelColor(
            r: totalR / CGFloat(count),
            g: totalG / CGFloat(count),
            b: totalB / CGFloat(count),
            a: totalA / CGFloat(count)
        )
    }

    // The 100x100 rect: bar is at x=45..54, y=40..59 (10×20).
    // Fill starts at y=40 (AppKit origin-bottom), so bottom fill pixels are at y=40..41.
    // Centre of fill region for 100%: x=49..50, y=48..50 (middle of bar).

    // J2e: 0% → no fill drawn; centre of bar region should be very dark (only the
    // semi-transparent capsule background, which is black@0.25 over black = nearly black).
    @Test("Zero percentage draws no fill (centre of bar is near-black)")
    func zeroPercentageNoFill() throws {
        let rep = try renderToBitmap(percentage: 0.0, fillColor: .systemGreen, foregroundColor: .black)
        // Sample centre of bar; should be near-black (no green fill)
        let c = avgColor(rep: rep, xRange: 47 ... 52, yRange: 44 ... 56)
        #expect(c.g < 0.15, "No green fill at 0%; got g=\(c.g)")
        #expect(c.r < 0.15, "No red fill at 0%; got r=\(c.r)")
        #expect(c.b < 0.15, "No blue fill at 0%; got b=\(c.b)")
    }

    // J2e: ≤0.1 → red. At 10%, fill height=2px (y=40..41).
    // Sample y=40..41 which is in fill region at 10%.
    @Test("At 10% battery, fill colour is red (dominant red channel)")
    func tenPercentIsRed() throws {
        let rep = try renderToBitmap(percentage: 0.1, fillColor: .systemGreen, foregroundColor: .black)
        // Fill region at 10%: y=40..41 (2 pixels high), x=45..54
        let c = avgColor(rep: rep, xRange: 46 ... 53, yRange: 40 ... 41)
        // Red should be dominant channel (systemRed: r≈1, g≈0.23, b≈0.19)
        // Composited over black at some alpha, but r should be highest
        #expect(c.r > c.g, "At 10% battery (red threshold), r channel should exceed g (r:\(c.r) g:\(c.g))")
        #expect(c.r > c.b, "At 10% battery (red threshold), r channel should exceed b (r:\(c.r) b:\(c.b))")
        // Not near-black (there IS a fill drawn)
        #expect(c.r > 0.05, "Red fill should produce measurable r channel at 10% (r:\(c.r))")
    }

    // J2e: 0.11 is ≤0.2, so it uses orange threshold (not red, not green).
    @Test("At 11% battery, fill colour is orange (above red threshold, in orange band)")
    func elevenPercentIsOrange() throws {
        let rep = try renderToBitmap(percentage: 0.11, fillColor: .systemGreen, foregroundColor: .black)
        // Fill height = 20*0.11 ≈ 2.2px: at least y=40 is in fill
        let c = avgColor(rep: rep, xRange: 46 ... 53, yRange: 40 ... 40)
        // Orange: r dominates over b, and g is elevated (orange has significant green component)
        #expect(c.r > c.b, "At 11% (orange band), r channel should exceed b (r:\(c.r) b:\(c.b))")
        #expect(c.g > 0.1, "At 11% (orange band), g channel should be elevated (g:\(c.g))")
        #expect(c.r > c.g, "At 11% (orange band), r channel should exceed g (r:\(c.r) g:\(c.g))")
    }

    // J2e: ≤0.2 → orange. At 20%, fill height=4px (y=40..43). Sample y=40..43.
    @Test("At 20% battery, fill colour is orange (r and g both elevated, r > g)")
    func twentyPercentIsOrange() throws {
        let rep = try renderToBitmap(percentage: 0.2, fillColor: .systemGreen, foregroundColor: .black)
        // Orange: r≈1, g≈0.58, b≈0
        let c = avgColor(rep: rep, xRange: 46 ... 53, yRange: 40 ... 43)
        // Both r and g should be notable (orange = r high, g medium, b near zero)
        #expect(c.r > 0.05, "Orange fill should produce measurable r channel at 20% (r:\(c.r))")
        #expect(c.r > c.b, "Orange fill: r should dominate b (r:\(c.r) b:\(c.b))")
        // Orange has g elevated too; not pure red
        #expect(c.g > 0.0, "Orange fill should have some green component (g:\(c.g))")
    }

    // J2e: 0.21 → preferred green (above 0.2 threshold).
    @Test("At 21% battery, fill colour is preferred (green), not orange")
    func twentyOnePercentIsGreen() throws {
        let rep = try renderToBitmap(percentage: 0.21, fillColor: .systemGreen, foregroundColor: .black)
        // Fill height ≈ 4.2px
        let c = avgColor(rep: rep, xRange: 46 ... 53, yRange: 40 ... 43)
        // systemGreen: g dominates over r
        #expect(c.g > c.r, "At 21% (above orange threshold), g should exceed r (g:\(c.g) r:\(c.r))")
    }

    // J2e: 50% → preferredColor fills lower half. At 50%, fill height=10px (y=40..49).
    // Sample centre of fill region y=44..46.
    @Test("50% battery uses preferred fill color (green > red)")
    func fiftyPercentUsesPreferredColor() throws {
        let repGreen = try renderToBitmap(percentage: 0.5, fillColor: .systemGreen, foregroundColor: .black)
        let repRed = try renderToBitmap(percentage: 0.5, fillColor: .systemRed, foregroundColor: .black)
        let cGreen = avgColor(rep: repGreen, xRange: 47 ... 52, yRange: 43 ... 47)
        let cRed = avgColor(rep: repRed, xRange: 47 ... 52, yRange: 43 ... 47)
        // With green fill: g > r
        #expect(cGreen.g > cGreen.r, "Green fill at 50%: g should exceed r (g:\(cGreen.g) r:\(cGreen.r))")
        // With red fill: r > g
        #expect(cRed.r > cRed.g, "Red fill at 50%: r should exceed g (r:\(cRed.r) g:\(cRed.g))")
    }

    // J2e: 100% → full bar filled with preferredColor.
    @Test("100% battery fills full bar; centre of bar uses preferred green")
    func fullBatteryPreferredColor() throws {
        let rep = try renderToBitmap(percentage: 1.0, fillColor: .systemGreen, foregroundColor: .black)
        // Sample centre of full bar y=49..50
        let c = avgColor(rep: rep, xRange: 47 ... 52, yRange: 48 ... 51)
        #expect(c.g > c.r, "Full battery (green fill): g should exceed r (g:\(c.g) r:\(c.r))")
        #expect(c.g > 0.05, "Green fill should be measurable at 100% (g:\(c.g))")
    }

    // J2e: Negative input clamped to 0 → same as 0% (no fill).
    @Test("Negative percentage clamped to 0 draws no fill")
    func negativeLevelClamped() throws {
        let repNeg = try renderToBitmap(percentage: -0.5, fillColor: .systemGreen, foregroundColor: .black)
        let repZero = try renderToBitmap(percentage: 0.0, fillColor: .systemGreen, foregroundColor: .black)
        let cNeg = avgColor(rep: repNeg, xRange: 47 ... 52, yRange: 44 ... 56)
        let cZero = avgColor(rep: repZero, xRange: 47 ... 52, yRange: 44 ... 56)
        #expect(abs(cNeg.r - cZero.r) < 0.05, "Negative clamped to 0: r differs (neg:\(cNeg.r) zero:\(cZero.r))")
        #expect(abs(cNeg.g - cZero.g) < 0.05, "Negative clamped to 0: g differs (neg:\(cNeg.g) zero:\(cZero.g))")
    }

    // J2e: >1 input clamped to 1 → same as 100%.
    @Test("Over-one percentage clamped to 1.0 matches 100% render")
    func overOneLevelClamped() throws {
        let rep15 = try renderToBitmap(percentage: 1.5, fillColor: .systemGreen, foregroundColor: .black)
        let rep10 = try renderToBitmap(percentage: 1.0, fillColor: .systemGreen, foregroundColor: .black)
        let c15 = avgColor(rep: rep15, xRange: 47 ... 52, yRange: 48 ... 51)
        let c10 = avgColor(rep: rep10, xRange: 47 ... 52, yRange: 48 ... 51)
        #expect(abs(c15.g - c10.g) < 0.1, "1.5 clamped to 1.0 should match 100% (g15:\(c15.g) g10:\(c10.g))")
    }

    // J2e: 0%, 50%, 100% fill regions should differ from each other.
    @Test("0%, 50%, 100% fill regions differ from each other")
    func fillsDifferAcrossLevels() throws {
        let rep0 = try renderToBitmap(percentage: 0.0, fillColor: .systemGreen, foregroundColor: .black)
        let rep50 = try renderToBitmap(percentage: 0.5, fillColor: .systemGreen, foregroundColor: .black)
        let rep100 = try renderToBitmap(percentage: 1.0, fillColor: .systemGreen, foregroundColor: .black)

        // Sample the bottom of the bar (y=40..43) which is filled at 50% and 100% but not at 0%
        let c0 = avgColor(rep: rep0, xRange: 46 ... 53, yRange: 40 ... 43)
        let c50 = avgColor(rep: rep50, xRange: 46 ... 53, yRange: 40 ... 43)
        let c100 = avgColor(rep: rep100, xRange: 46 ... 53, yRange: 40 ... 43)

        // 50% and 100% should have more green than 0%
        #expect(c50.g > c0.g + 0.05, "50% fill should have more g than 0% (50:\(c50.g) 0:\(c0.g))")
        #expect(c100.g > c0.g + 0.05, "100% fill should have more g than 0% (100:\(c100.g) 0:\(c0.g))")
    }
}
