import AppKit
import SwiftUI

extension Color {
    /// Initialize Color from a hex string (e.g., "#34C759" or "34C759")
    init(hex: String) {
        let hex = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&int)

        let r, g, b, a: UInt64
        switch hex.count {
        case 6: // RGB
            (r, g, b, a) = ((int >> 16) & 0xFF, (int >> 8) & 0xFF, int & 0xFF, 255)
        case 8: // RGBA
            (r, g, b, a) = ((int >> 24) & 0xFF, (int >> 16) & 0xFF, (int >> 8) & 0xFF, int & 0xFF)
        default:
            (r, g, b, a) = (128, 128, 128, 255)
        }

        self.init(
            .sRGB,
            red: Double(r) / 255.0,
            green: Double(g) / 255.0,
            blue: Double(b) / 255.0,
            opacity: Double(a) / 255.0
        )
    }

    /// Convert Color to hex string via NSColor
    func toHex() -> String {
        NSColor(self).toHex()
    }
}

extension Color: @retroactive RawRepresentable {
    public init?(rawValue: String) {
        self.init(hex: rawValue)
    }

    public var rawValue: String {
        toHex()
    }
}

extension NSColor {
    /// Convert NSColor to hex string
    func toHex() -> String {
        guard let color = usingColorSpace(.sRGB) else { return "#808080" }
        let r = Self.hexComponent(color.redComponent)
        let g = Self.hexComponent(color.greenComponent)
        let b = Self.hexComponent(color.blueComponent)
        return String(format: "#%02X%02X%02X", r, g, b)
    }

    private static func hexComponent(_ value: CGFloat) -> Int {
        Int(round(min(max(value, 0), 1) * 255))
    }
}
