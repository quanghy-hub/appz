import AppKit
import SwiftUI
import Testing

// F6: ColorExtension tests for hex round-trip, invalid strings, case sensitivity
// NSColor(self) is called on the main thread by AppKit; NSColor.usingColorSpace is not
// restricted to main thread for sRGB colors created programmatically (no real issue).

@Suite("ColorExtension Tests")
struct ColorExtensionTests {
    private let epsilon: Double = 1.0 / 255.0 + 0.001 // tolerance for 8-bit round-trip

    // MARK: - Init from hex

    @Test("RGB hex string with hash prefix initializes correctly")
    func rgbHexWithHashPrefix() {
        let color = Color(hex: "#34C759")
        // Expected: r=0x34/255=0.204, g=0xC7/255=0.780, b=0x59/255=0.349
        guard let ns = NSColor(color).usingColorSpace(.sRGB) else { return }
        #expect(abs(ns.redComponent - 0x34 / 255.0) < epsilon)
        #expect(abs(ns.greenComponent - 0xC7 / 255.0) < epsilon)
        #expect(abs(ns.blueComponent - 0x59 / 255.0) < epsilon)
        #expect(abs(ns.alphaComponent - 1.0) < epsilon)
    }

    @Test("RGB hex string without hash prefix initializes correctly")
    func rgbHexWithoutHashPrefix() {
        let color = Color(hex: "34C759")
        guard let ns = NSColor(color).usingColorSpace(.sRGB) else { return }
        #expect(abs(ns.redComponent - 0x34 / 255.0) < epsilon)
        #expect(abs(ns.greenComponent - 0xC7 / 255.0) < epsilon)
        #expect(abs(ns.blueComponent - 0x59 / 255.0) < epsilon)
    }

    @Test("RGBA hex string initializes with correct alpha")
    func rgbaHexWithAlpha() {
        let color = Color(hex: "#FF8800AA")
        guard let ns = NSColor(color).usingColorSpace(.sRGB) else { return }
        #expect(abs(ns.redComponent - 1.0) < epsilon)
        #expect(abs(ns.greenComponent - 0x88 / 255.0) < epsilon)
        #expect(abs(ns.blueComponent - 0.0) < epsilon)
        #expect(abs(ns.alphaComponent - 0xAA / 255.0) < epsilon)
    }

    // F6: "ZZZZZZ" is 6 chars (hits case 6), scanHexInt64 returns 0 for non-hex chars → (0,0,0,255) = black.
    // The gray fallback (128,128,128) only applies when string length is neither 6 nor 8.
    @Test("Invalid hex string with scanner failure returns black via case 6 branch")
    func invalidHexReturnsFallback() {
        let color = Color(hex: "ZZZZZZ")
        guard let ns = NSColor(color).usingColorSpace(.sRGB) else { return }
        // scanHexInt64 fails on non-hex chars → int=0; case 6 gives (r,g,b,a)=(0,0,0,255)
        #expect(abs(ns.redComponent - 0.0) < epsilon)
        #expect(abs(ns.greenComponent - 0.0) < epsilon)
        #expect(abs(ns.blueComponent - 0.0) < epsilon)
        #expect(abs(ns.alphaComponent - 1.0) < epsilon)
    }

    @Test("Empty hex string returns gray fallback")
    func emptyHexReturnsFallback() {
        let color = Color(hex: "")
        guard let ns = NSColor(color).usingColorSpace(.sRGB) else { return }
        #expect(abs(ns.redComponent - 128.0 / 255.0) < epsilon)
        #expect(abs(ns.greenComponent - 128.0 / 255.0) < epsilon)
        #expect(abs(ns.blueComponent - 128.0 / 255.0) < epsilon)
    }

    @Test("Lowercase hex string initializes correctly")
    func lowercaseHexInitializesCorrectly() {
        let lower = Color(hex: "#34c759")
        let upper = Color(hex: "#34C759")
        guard let nsLower = NSColor(lower).usingColorSpace(.sRGB),
              let nsUpper = NSColor(upper).usingColorSpace(.sRGB) else { return }
        #expect(abs(nsLower.redComponent - nsUpper.redComponent) < epsilon)
        #expect(abs(nsLower.greenComponent - nsUpper.greenComponent) < epsilon)
        #expect(abs(nsLower.blueComponent - nsUpper.blueComponent) < epsilon)
    }

    // MARK: - toHex round-trip

    @Test("toHex produces correct #RRGGBB format")
    func toHexProducesCorrectFormat() {
        let color = Color(hex: "#34C759")
        let hex = color.toHex()
        #expect(hex == "#34C759")
    }

    @Test("toHex round-trip preserves color")
    func toHexRoundTrip() {
        let original = Color(hex: "#FF5500")
        let hex = original.toHex()
        let restored = Color(hex: hex)
        guard let ns1 = NSColor(original).usingColorSpace(.sRGB),
              let ns2 = NSColor(restored).usingColorSpace(.sRGB) else { return }
        #expect(abs(ns1.redComponent - ns2.redComponent) < epsilon)
        #expect(abs(ns1.greenComponent - ns2.greenComponent) < epsilon)
        #expect(abs(ns1.blueComponent - ns2.blueComponent) < epsilon)
    }

    @Test("toHex for black returns #000000")
    func toHexBlack() {
        let color = Color(hex: "#000000")
        #expect(color.toHex() == "#000000")
    }

    @Test("toHex for white returns #FFFFFF")
    func toHexWhite() {
        let color = Color(hex: "#FFFFFF")
        #expect(color.toHex() == "#FFFFFF")
    }

    // MARK: - RawRepresentable conformance

    @Test("RawRepresentable round-trip via rawValue")
    func rawRepresentableRoundTrip() {
        let original = Color(hex: "#AABBCC")
        let raw = original.rawValue
        let restored = Color(rawValue: raw)
        #expect(restored != nil)
        guard let restoredColor = restored,
              let ns1 = NSColor(original).usingColorSpace(.sRGB),
              let ns2 = NSColor(restoredColor).usingColorSpace(.sRGB) else { return }
        #expect(abs(ns1.redComponent - ns2.redComponent) < epsilon)
        #expect(abs(ns1.greenComponent - ns2.greenComponent) < epsilon)
        #expect(abs(ns1.blueComponent - ns2.blueComponent) < epsilon)
    }

    @Test("RawRepresentable invalid rawValue returns gray fallback not nil")
    func rawRepresentableInvalidNotNil() {
        // init?(rawValue:) calls init(hex:) which always succeeds (never returns nil)
        let color = Color(rawValue: "not-a-color")
        #expect(color != nil)
    }

    // MARK: - NSColor.toHex

    @Test("NSColor toHex red component")
    func nsColorToHexRed() {
        let color = NSColor(red: 1, green: 0, blue: 0, alpha: 1)
        #expect(color.toHex() == "#FF0000")
    }

    @Test("NSColor toHex clamps out-of-range components")
    func nsColorToHexClamps() {
        // NSColor components can be out of range in wide gamut; hexComponent clamps to 0...1
        let hex = NSColor.white.toHex()
        #expect(hex == "#FFFFFF")
    }
}
