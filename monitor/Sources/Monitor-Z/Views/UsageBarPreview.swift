import SwiftUI

/// Converts a 0.0–1.0 usage fraction to a display percentage integer,
/// clamped to 0...100 and using rounded() to avoid truncation bias.
/// NaN and out-of-range inputs are clamped safely.
func usageDisplayPercent(_ usage: Double) -> Int {
    guard usage.isFinite else { return 0 }
    return Int((usage * 100).rounded().clamped(to: 0 ... 100))
}

private extension Double {
    func clamped(to range: ClosedRange<Double>) -> Double {
        min(max(self, range.lowerBound), range.upperBound)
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
                            useThresholdColoring ? (
                                usage > 0.9 ? Color.red :
                                    usage > 0.75 ? Color.orange :
                                    color
                            ) : color
                        )
                        .frame(
                            width: geometry.size.width * min(max(usage, 0), 1),
                            height: 10
                        )
                }
                .frame(height: 10)
            }
            .frame(minWidth: 60)

            Text("\(usageDisplayPercent(usage))%\(suffix)")
                .font(.system(size: 10, weight: .medium, design: .monospaced))
                .frame(width: suffix.isEmpty ? 34 : 48, alignment: .trailing)
        }
    }
}
