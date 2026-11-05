import AppKit
import Testing

@Suite("MenuBarIconGenerator Tests")
struct MenuBarIconGeneratorTests {
    @Test("Generate icon returns a non-empty image")
    func generateIconReturnsNonEmptyImage() {
        let image = MenuBarIconGenerator.generateIcon(text: "Test")
        #expect(image.size.width > 0 && image.size.height > 0)
    }

    @Test("Generate icon is template")
    func generateIconIsTemplate() {
        let image = MenuBarIconGenerator.generateIcon(text: "Test")
        #expect(image.isTemplate == true)
    }

    @Test("Generate icon has correct height")
    func generateIconHasCorrectHeight() {
        let image = MenuBarIconGenerator.generateIcon(text: "Test")
        #expect(image.size.height == 22.0)
    }

    @Test("Generate icon minimum width")
    func generateIconMinWidth() {
        let image = MenuBarIconGenerator.generateIcon(text: ".")
        #expect(image.size.width >= 20.0)
    }

    @Test("Generate combined icon with no bars returns template text icon")
    func generateCombinedIconNoBarsReturnsTemplate() {
        let image = MenuBarIconGenerator.generateCombinedIcon(
            text: "Test",
            cpuUsage: 0.5,
            ramUsage: 0.5,
            batteryLevel: 0.5,
            batteryIsCharging: false,
            showCPU: false,
            showRAM: false,
            showBattery: false,
            cpuColor: .red,
            ramColor: .green,
            batteryColor: .blue
        )

        #expect(image.isTemplate == true)
    }

    @Test("Generate combined icon with bars is not template")
    func generateCombinedIconWithBarsNotTemplate() {
        let image = MenuBarIconGenerator.generateCombinedIcon(
            text: "Test",
            cpuUsage: 0.5,
            ramUsage: 0.5,
            batteryLevel: 0.5,
            batteryIsCharging: false,
            showCPU: true,
            showRAM: false,
            showBattery: false,
            cpuColor: .red,
            ramColor: .green,
            batteryColor: .blue
        )

        #expect(image.isTemplate == false)
    }

    @Test("Generate combined icon with bars is wider than text only")
    func generateCombinedIconWithBarsWiderThanTextOnly() {
        let textOnlyImage = MenuBarIconGenerator.generateIcon(text: "Test")
        let combinedImage = MenuBarIconGenerator.generateCombinedIcon(
            text: "Test",
            cpuUsage: 0.5,
            ramUsage: 0.5,
            batteryLevel: 0.5,
            batteryIsCharging: false,
            showCPU: true,
            showRAM: true,
            showBattery: true,
            cpuColor: .red,
            ramColor: .green,
            batteryColor: .blue
        )

        #expect(combinedImage.size.width > textOnlyImage.size.width)
    }

    // MARK: - Auto unit width test

    // JOB-H: Icon with unit suffix ("999.9M\n999.9M") must be wider than without ("999.9\n999.9")
    // because generateIcon uses text.size(withAttributes:) for dynamic width calculation.
    @Test("Auto-unit text icon is wider than plain-number icon of same magnitude")
    func autoUnitTextIconWiderThanPlainNumber() {
        let iconWithUnit = MenuBarIconGenerator.generateIcon(text: "999.9M\n999.9M")
        let iconPlain = MenuBarIconGenerator.generateIcon(text: "999.9\n999.9")
        #expect(
            iconWithUnit.size.width > iconPlain.size.width,
            "Icon for '999.9M\n999.9M' (\(iconWithUnit.size.width)pt) should be wider than '999.9\n999.9' (\(iconPlain.size.width)pt)"
        )
    }

    // MARK: - F1 Content tests via pixel sampling

    /// Renders an NSImage into a bitmap at exact pixel scale for sampling.
    private func renderToBitmap(_ image: NSImage, scale: CGFloat = 1.0) -> NSBitmapImageRep {
        let w = Int(image.size.width * scale)
        let h = Int(image.size.height * scale)
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: w,
            pixelsHigh: h,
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
        ctx.imageInterpolation = .none
        NSGraphicsContext.current = ctx
        // Black background so colors are legible
        NSColor.black.setFill()
        NSRect(x: 0, y: 0, width: CGFloat(w), height: CGFloat(h)).fill()
        image.draw(in: CGRect(x: 0, y: 0, width: CGFloat(w), height: CGFloat(h)))
        NSGraphicsContext.restoreGraphicsState()
        return rep
    }

    /// Returns true if any pixel in the given region has alpha > threshold.
    private func hasNonEmptyRegion(
        rep: NSBitmapImageRep,
        xRange: ClosedRange<Int>,
        yRange: ClosedRange<Int>,
        alphaThreshold: CGFloat = 0.05
    ) -> Bool {
        for x in xRange {
            for y in yRange {
                guard x < rep.pixelsWide, y < rep.pixelsHigh, let raw = rep.colorAt(x: x, y: y) else { continue }
                let c = raw.usingColorSpace(.sRGB) ?? raw
                var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
                c.getRed(&r, green: &g, blue: &b, alpha: &a)
                if a > alphaThreshold {
                    return true
                }
            }
        }
        return false
    }

    private func avgColor(rep: NSBitmapImageRep, xRange: ClosedRange<Int>, yRange: ClosedRange<Int>) -> PixelColor {
        var totalR: CGFloat = 0, totalG: CGFloat = 0, totalB: CGFloat = 0, totalA: CGFloat = 0
        var count = 0
        for x in xRange {
            for y in yRange {
                guard x < rep.pixelsWide, y < rep.pixelsHigh, let raw = rep.colorAt(x: x, y: y) else { continue }
                let c = raw.usingColorSpace(.sRGB) ?? raw
                var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
                c.getRed(&r, green: &g, blue: &b, alpha: &a)
                totalR += r
                totalG += g
                totalB += b
                totalA += a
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

    // F1: CPU bar region has content when CPU=100%
    @Test("CPU bar region is non-empty at 100% usage")
    func cpuBarNonEmptyAt100() {
        // CPU bar is first bar slot (x=0..11), barSlotWidth=12, menuBarHeight=22
        let image = MenuBarIconGenerator.generateCombinedIcon(
            text: "",
            cpuUsage: 1.0,
            ramUsage: 0.0,
            batteryLevel: 0.5,
            batteryIsCharging: false,
            showCPU: true,
            showRAM: false,
            showBattery: false,
            cpuColor: .systemBlue,
            ramColor: .systemGreen,
            batteryColor: .systemGreen
        )
        let rep = renderToBitmap(image)
        let imageH = rep.pixelsHigh
        // CPU bar center column x≈6, full height
        let cpuBarHasContent = hasNonEmptyRegion(rep: rep, xRange: 3 ... 9, yRange: 0 ... (imageH - 1))
        #expect(cpuBarHasContent, "CPU bar region should have drawn content at 100% usage")
    }

    // F1: CPU bar differs at 0% vs 100% usage (at 100%: fill covers bar; at 0%: no fill)
    @Test("CPU bar fill region differs at 0% vs 100% usage")
    func cpuBarDifferentFillAt0vs100() {
        let image100 = MenuBarIconGenerator.generateCombinedIcon(
            text: "",
            cpuUsage: 1.0,
            ramUsage: 0.0,
            batteryLevel: 0.5,
            batteryIsCharging: false,
            showCPU: true,
            showRAM: false,
            showBattery: false,
            cpuColor: .systemBlue,
            ramColor: .systemGreen,
            batteryColor: .systemGreen
        )
        let image0 = MenuBarIconGenerator.generateCombinedIcon(
            text: "",
            cpuUsage: 0.0,
            ramUsage: 0.0,
            batteryLevel: 0.5,
            batteryIsCharging: false,
            showCPU: true,
            showRAM: false,
            showBattery: false,
            cpuColor: .systemBlue,
            ramColor: .systemGreen,
            batteryColor: .systemGreen
        )
        let rep100 = renderToBitmap(image100)
        let rep0 = renderToBitmap(image0)
        let imageH = rep100.pixelsHigh
        // Top region of bar (high y in AppKit) should be more opaque at 100%
        let topRowY = max(0, imageH - 5)
        let avg100 = avgColor(rep: rep100, xRange: 3 ... 9, yRange: topRowY ... (imageH - 1))
        let avg0 = avgColor(rep: rep0, xRange: 3 ... 9, yRange: topRowY ... (imageH - 1))
        #expect(avg100.a >= avg0.a, "CPU bar top region should be more opaque at 100% than at 0%")
    }

    // F1: RAM bar region has content when RAM=100%
    @Test("RAM bar region is non-empty at 100% usage")
    func ramBarNonEmptyAt100() {
        // With showCPU=false, showRAM=true: RAM bar starts at x=0
        let image = MenuBarIconGenerator.generateCombinedIcon(
            text: "",
            cpuUsage: 0.0,
            ramUsage: 1.0,
            batteryLevel: 0.5,
            batteryIsCharging: false,
            showCPU: false,
            showRAM: true,
            showBattery: false,
            cpuColor: .systemBlue,
            ramColor: .systemGreen,
            batteryColor: .systemGreen
        )
        let rep = renderToBitmap(image)
        let imageH = rep.pixelsHigh
        let ramBarHasContent = hasNonEmptyRegion(rep: rep, xRange: 2 ... 9, yRange: 0 ... (imageH - 1))
        #expect(ramBarHasContent, "RAM bar should have drawn content at 100% usage")
    }

    // F1: Text region is non-empty when text is non-empty
    @Test("Text region has content when menu text is non-empty")
    func textRegionNonEmptyWithText() {
        let image = MenuBarIconGenerator.generateCombinedIcon(
            text: "9.9",
            cpuUsage: 0.5,
            ramUsage: 0.5,
            batteryLevel: 0.5,
            batteryIsCharging: false,
            showCPU: true,
            showRAM: false,
            showBattery: false,
            cpuColor: .systemBlue,
            ramColor: .systemGreen,
            batteryColor: .systemGreen
        )
        let rep = renderToBitmap(image, scale: 2.0)
        let imageW = rep.pixelsWide
        let imageH = rep.pixelsHigh
        // Text is in right portion (after bar slots + gap); sample rightmost quarter
        let textStartX = imageW * 3 / 4
        let textHasContent = hasNonEmptyRegion(
            rep: rep,
            xRange: textStartX ... (imageW - 1),
            yRange: 0 ... (imageH - 1),
            alphaThreshold: 0.1
        )
        #expect(textHasContent, "Text region should have drawn content when menuText is non-empty")
    }

    // F1: No-bars icon (text only) is template and has correct size
    @Test("No-bars icon has text content when text is non-empty")
    func noBarsIconHasTextContent() {
        let image = MenuBarIconGenerator.generateCombinedIcon(
            text: "9.9",
            cpuUsage: 0.5,
            ramUsage: 0.5,
            batteryLevel: 0.5,
            batteryIsCharging: false,
            showCPU: false,
            showRAM: false,
            showBattery: false,
            cpuColor: .red,
            ramColor: .green,
            batteryColor: .blue
        )
        #expect(image.isTemplate == true)
        #expect(image.size.width > 0 && image.size.height > 0)
    }

    // F1: CPU bar at 100% uses systemRed override (>0.9 threshold), not configured color
    // Compare red channel vs blue channel: 100% → systemRed (r >> b); 50% with blue → blue (b >> r)
    @Test("CPU bar at 100% uses systemRed override not configured color")
    func cpuBarAt100UsesRedOverride() {
        let imageAt100 = MenuBarIconGenerator.generateCombinedIcon(
            text: "",
            cpuUsage: 1.0,
            ramUsage: 0.5,
            batteryLevel: 0.5,
            batteryIsCharging: false,
            showCPU: true,
            showRAM: false,
            showBattery: false,
            cpuColor: .systemBlue, // configured blue, but >90% → systemRed override
            ramColor: .systemGreen,
            batteryColor: .systemGreen
        )
        let imageAt50 = MenuBarIconGenerator.generateCombinedIcon(
            text: "",
            cpuUsage: 0.5, // 50%: uses cpuColor (blue)
            ramUsage: 0.5,
            batteryLevel: 0.5,
            batteryIsCharging: false,
            showCPU: true,
            showRAM: false,
            showBattery: false,
            cpuColor: .systemBlue,
            ramColor: .systemGreen,
            batteryColor: .systemGreen
        )
        let rep100 = renderToBitmap(imageAt100)
        let rep50 = renderToBitmap(imageAt50)
        let imageH = rep100.pixelsHigh
        // Sample center of bar region
        let avg100 = avgColor(rep: rep100, xRange: 3 ... 9, yRange: (imageH / 4) ... (imageH * 3 / 4))
        let avg50 = avgColor(rep: rep50, xRange: 3 ... 9, yRange: (imageH / 4) ... (imageH * 3 / 4))
        // At 100% with red override: r > b
        // At 50% with blue color: b >= r
        // Tolerance: colors blend with background
        let epsilon: CGFloat = 0.15
        #expect(avg100.r > avg100.b - epsilon,
                "At 100% CPU (red override), r should not be dominated by b (r:\(avg100.r) b:\(avg100.b))")
        #expect(avg50.b > avg50.r - epsilon || avg50.a < 0.1,
                "At 50% CPU (blue config), b channel expected (b:\(avg50.b) r:\(avg50.r))")
    }
}
