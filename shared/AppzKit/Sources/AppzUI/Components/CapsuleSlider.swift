import SwiftUI

public struct CapsuleSlider: View {
    @Binding public var value: Double
    public let range: ClosedRange<Double>
    public var step: Double
    public var accentColor: Color

    @State private var isHovering = false
    @State private var isDragging = false

    public init(
        value: Binding<Double>,
        range: ClosedRange<Double>,
        step: Double = 1.0,
        accentColor: Color = .accentColor
    ) {
        self._value = value
        self.range = range
        self.step = step
        self.accentColor = accentColor
    }

    public var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let height = geometry.size.height

            let percentage = CGFloat((value - range.lowerBound) / (range.upperBound - range.lowerBound))
            let fillWidth = max(0, min(width, percentage * width))

            ZStack(alignment: .leading) {
                // Background Track
                RoundedRectangle(cornerRadius: height / 2)
                    .fill(isHovering ? Color.primary.opacity(0.12) : Color.primary.opacity(0.08))

                // Active Fill
                RoundedRectangle(cornerRadius: height / 2)
                    .fill(isDragging ? accentColor : accentColor.opacity(0.85))
                    .frame(width: fillWidth)
            }
            .contentShape(RoundedRectangle(cornerRadius: height / 2))
            .accessibilityLabel("Slider")
            .accessibilityValue("\(Int(value))")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: value = min(range.upperBound, value + step)
                case .decrement: value = max(range.lowerBound, value - step)
                @unknown default: break
                }
            }
            .onHover { hovering in
                withAnimation(.easeOut(duration: 0.15)) {
                    isHovering = hovering
                }
            }
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        isDragging = true
                        let locationX = gesture.location.x
                        let ratio = Double(max(0, min(width, locationX)) / width)
                        let rawValue = range.lowerBound + ratio * (range.upperBound - range.lowerBound)
                        let roundedValue = round(rawValue / step) * step
                        value = max(range.lowerBound, min(range.upperBound, roundedValue))
                    }
                    .onEnded { _ in
                        isDragging = false
                    }
            )
        }
    }
}
