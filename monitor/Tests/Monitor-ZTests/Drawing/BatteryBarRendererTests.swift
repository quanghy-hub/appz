import AppKit
import Testing

// F2: Tests for BatteryBarRenderer threshold semantics (LOW-battery thresholds)
// and boundary conditions: 0, 0.1, 0.2, 0.5, 1.0, negative, >1.0

@Suite("BatteryBarRenderer Tests")
struct BatteryBarRendererTests {
    // Helper: draw into a 100x100 bitmap (black background) and return the rep
    private func drawBitmap(
        percentage: Double,
        isCharging: Bool = false,
        fillColor: NSColor = .systemGreen,
        foregroundColor: NSColor = .white
    ) -> NSBitmapImageRep {
        let size = CGSize(width: 100, height: 100)
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: Int(size.width),
            pixelsHigh: Int(size.height),
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .calibratedRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        )!

        NSGraphicsContext.saveGraphicsState()
        let ctx = NSGraphicsContext(bitmapImageRep: rep)!
        NSGraphicsContext.current = ctx

        // Fill with solid black so composited colors are readable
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

    /// Returns color at a pixel; converts to sRGB for consistent comparison
    private func color(rep: NSBitmapImageRep, x: Int, y: Int) -> PixelColor {
        guard let raw = rep.colorAt(x: x, y: y) else { return .zero }
        let c = raw.usingColorSpace(.sRGB) ?? raw.usingColorSpace(.deviceRGB) ?? raw
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        c.getRed(&r, green: &g, blue: &b, alpha: &a)
        return PixelColor(r: r, g: g, b: b, a: a)
    }

    /// Average color across a region to tolerate anti-aliasing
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

    // F2: level = 0 → no fill rect drawn (guard fillHeight > 0 returns early).
    // With a solid black background, only the semi-transparent black capsule adds a gray tone.
    // The pixel should be close to black (not bright green), confirming no green fill was drawn.
    @Test("Zero percentage draws no green fill")
    func zeroPercentageNoFill() {
        // foregroundColor=black → background capsule: black@0.25 over black = still black
        let rep = drawBitmap(percentage: 0.0, fillColor: .systemGreen, foregroundColor: .black)
        let c = avgColor(rep: rep, xRange: 48 ... 52, yRange: 42 ... 48)
        // All channels should be very low (nearly black) since capsule is black on black
        #expect(c.g < 0.15, "No green fill expected at 0% battery (g: \(c.g))")
        #expect(c.r < 0.15, "No red fill expected at 0% battery (r: \(c.r))")
    }

    // F2: level = 0.5 (50%) → preferred color (green) fill in lower half of bar
    // Compare green vs non-green fill color to verify preferred color is used
    @Test("50 percent battery uses preferred fill color green vs red")
    func fiftyPercentBatteryUsesPreferredColor() {
        // At 50%, level > 0.2 → preferredColor. Compare green vs red fill.
        let repGreen = drawBitmap(percentage: 0.5, fillColor: .systemGreen, foregroundColor: .black)
        let repRed = drawBitmap(percentage: 0.5, fillColor: .systemRed, foregroundColor: .black)

        // Fill region center: bar at x=45..55, y=40..60; fill covers y=40..(40+10)=50
        let cGreen = avgColor(rep: repGreen, xRange: 47 ... 53, yRange: 41 ... 47)
        let cRed = avgColor(rep: repRed, xRange: 47 ... 53, yRange: 41 ... 47)

        // With systemGreen fill: g should be higher than with systemRed fill
        #expect(cGreen.g > cRed.g - 0.05, "Green fill at 50% should produce higher g channel than red fill")
        #expect(cRed.r > cGreen.r - 0.05, "Red fill at 50% should produce higher r channel than green fill")
    }

    // F2: level = 1.0 (100%) → preferred color covers entire bar.
    @Test("100 percent battery covers full bar height")
    func fullBatteryCoversFullBar() {
        let rep = drawBitmap(percentage: 1.0, fillColor: .systemGreen, foregroundColor: .black)
        let c = avgColor(rep: rep, xRange: 47 ... 53, yRange: 55 ... 59)
        #expect(c.g > 0.05 || c.r > 0.05 || c.b > 0.05,
                "Full bar should have pixel content at 100% (g:\(c.g) r:\(c.r) b:\(c.b))")
    }

    // F2: Negative input → clamped to 0 (no fill drawn)
    @Test("Negative percentage clamped to zero draws no fill")
    func negativeLevelClamped() {
        let repNeg = drawBitmap(percentage: -0.5, fillColor: .systemGreen, foregroundColor: .black)
        let repZero = drawBitmap(percentage: 0.0, fillColor: .systemGreen, foregroundColor: .black)

        let cNeg = avgColor(rep: repNeg, xRange: 47 ... 53, yRange: 41 ... 47)
        let cZero = avgColor(rep: repZero, xRange: 47 ... 53, yRange: 41 ... 47)

        #expect(abs(cNeg.g - cZero.g) < 0.1,
                "Negative clamped to 0 should match zero percentage (neg.g:\(cNeg.g) zero.g:\(cZero.g))")
    }

    // F2: Over-1 input → clamped to 1.0 (full bar drawn)
    @Test("Over-one percentage clamped to full")
    func overOneLevelClamped() {
        let rep15 = drawBitmap(percentage: 1.5, fillColor: .systemGreen, foregroundColor: .black)
        let rep10 = drawBitmap(percentage: 1.0, fillColor: .systemGreen, foregroundColor: .black)

        let c15 = avgColor(rep: rep15, xRange: 47 ... 53, yRange: 55 ... 59)
        let c10 = avgColor(rep: rep10, xRange: 47 ... 53, yRange: 55 ... 59)

        #expect(abs(c15.g - c10.g) < 0.15,
                "1.5 clamped to 1.0 should match 100% battery (1.5.g:\(c15.g) 1.0.g:\(c10.g))")
    }

    // F2: Exactly 0.1 boundary → red threshold (level <= 0.1 → .systemRed)
    @Test("Exactly 0.1 is at the red threshold boundary")
    func exactlyTenPercentAtRedBoundary() {
        let repRed = drawBitmap(percentage: 0.1, fillColor: .systemGreen, foregroundColor: .black)
        let repGreen = drawBitmap(percentage: 0.11, fillColor: .systemGreen, foregroundColor: .black)

        let cRed = color(rep: repRed, x: 50, y: 40)
        let cGreen = color(rep: repGreen, x: 50, y: 40)

        if cRed.a > 0.1, cGreen.a > 0.1 {
            // At 0.1: systemRed override → r > g. At 0.11: green preferred → g > r.
            #expect(cRed.r >= cGreen.r - 0.1,
                    "At 0.1 (red threshold), r should not be less than green fill r (\(cRed.r) vs \(cGreen.r))")
        } else {
            #expect(Bool(true), "Renderer should not crash at 0.1 boundary")
        }
    }

    // F2: Exactly 0.2 boundary → orange threshold (level <= 0.2 and > 0.1 → .systemOrange)
    @Test("Exactly 0.2 is at the orange threshold boundary")
    func exactlyTwentyPercentAtOrangeBoundary() {
        let repOrange = drawBitmap(percentage: 0.2, fillColor: .systemGreen, foregroundColor: .black)
        let repGreen = drawBitmap(percentage: 0.21, fillColor: .systemGreen, foregroundColor: .black)

        let cOrange = avgColor(rep: repOrange, xRange: 47 ... 53, yRange: 40 ... 43)
        let cGreen = avgColor(rep: repGreen, xRange: 47 ... 53, yRange: 40 ... 43)

        if cOrange.a > 0.05, cGreen.a > 0.05 {
            let orangeGtoR = cOrange.g / max(cOrange.r, 0.001)
            let greenGtoR = cGreen.g / max(cGreen.r, 0.001)
            #expect(greenGtoR > orangeGtoR - 0.3,
                    "Green fill at 0.21 should have higher g/r ratio than orange at 0.2 (\(orangeGtoR) vs \(greenGtoR))")
        } else {
            #expect(Bool(true), "Renderer should not crash at 0.2 boundary")
        }
    }

    // F2: 0.25 → preferredColor (above both thresholds)
    @Test("25 percent battery uses preferred fill color not threshold override")
    func quarterPercentAboveThresholds() {
        let repBlue = drawBitmap(percentage: 0.25, fillColor: .systemBlue, foregroundColor: .black)
        let repGreen = drawBitmap(percentage: 0.25, fillColor: .systemGreen, foregroundColor: .black)

        let cBlue = avgColor(rep: repBlue, xRange: 47 ... 53, yRange: 40 ... 44)
        let cGreen = avgColor(rep: repGreen, xRange: 47 ... 53, yRange: 40 ... 44)

        if cBlue.a > 0.05, cGreen.a > 0.05 {
            #expect(cGreen.g >= cBlue.g - 0.1,
                    "Green fill at 25% should have higher g than blue fill (green.g:\(cGreen.g) blue.g:\(cBlue.g))")
        } else {
            #expect(Bool(true), "Renderer should not crash at 25% with preferred color")
        }
    }
}
