import AppKit
import Testing

/// Lightweight pixel color result used in drawing tests (avoids large-tuple lint violations).
struct PixelColor {
    let r: CGFloat
    let g: CGFloat
    let b: CGFloat
    let a: CGFloat

    static let zero = PixelColor(r: 0, g: 0, b: 0, a: 0)
}
