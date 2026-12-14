import AppKit
import SwiftUI

/// Shared percent conversion (once): finite non-negative values round to the nearest
/// integer percent; NaN/infinite/negative fall back to 0. Callers clamp if they need a cap.
extension Double {
    var percent: Int {
        guard isFinite, self >= 0 else { return 0 }
        return Int((self * 100).rounded())
    }

    func clamped(to range: ClosedRange<Double>) -> Double {
        min(max(self, range.lowerBound), range.upperBound)
    }
}

/// Converts a 0.0–1.0 usage fraction to a display percentage integer, clamped to 0...100.
func usageDisplayPercent(_ usage: Double) -> Int {
    min(usage.percent, 100)
}

/// Threshold tint for usage bars (CPU/RAM): red above 90%, orange above 75%, else the base color.
/// Battery uses separate low-level thresholds in BatteryBarRenderer and does not use this.
enum UsageTint {
    static func color(for usage: Double, base: Color) -> Color {
        if usage > 0.9 { return .red }
        if usage > 0.75 { return .orange }
        return base
    }

    static func nsColor(for usage: Double, base: NSColor) -> NSColor {
        if usage > 0.9 { return .systemRed }
        if usage > 0.75 { return .systemOrange }
        return base
    }
}

struct UsageBarPreview: View {
    let usage: Double
    let color: Color
    var useThresholdColoring: Bool = true
    var suffix: String = ""

    var body: some View {
        HStack(spacing: 4) {
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 3)
                    .fill(Color.primary.opacity(0.1))
                    .frame(height: 10)

                GeometryReader { geometry in
                    RoundedRectangle(cornerRadius: 3)
                        .fill(
                            useThresholdColoring ? UsageTint.color(for: usage, base: color) : color
                        )
                        .frame(
                            width: geometry.size.width * min(max(usage, 0), 1),
                            height: 10
                        )
                }
                .frame(height: 10)
            }
            .frame(minWidth: 60)

            Text("\(usageDisplayPercent(usage))%")
                .font(.caption2.weight(.medium).monospaced())
                .frame(width: 34, alignment: .trailing)

            // Fixed slot so an appearing suffix (battery charging bolt) never
            // changes the bar width or shifts the percentage.
            Text(suffix)
                .font(.caption2)
                .foregroundColor(.secondary)
                .frame(width: 14, alignment: .leading)
        }
    }
}
