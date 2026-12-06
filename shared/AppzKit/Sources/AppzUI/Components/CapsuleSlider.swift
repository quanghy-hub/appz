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
        _value = value
        self.range = range
        self.step = step
        self.accentColor = accentColor
    }

    public var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let height = geometry.size.height

            let percentage = CGFloat(Self.fillFraction(value: value, range: range))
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
                case .increment: value = Self.steppedValue(value, delta: Self.normalizedStep(step), range: range)
                case .decrement: value = Self.steppedValue(value, delta: -Self.normalizedStep(step), range: range)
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
                        // Không có bề rộng (chưa layout) thì giữ nguyên giá trị, tránh chia cho 0.
                        if let newValue = Self.dragValue(atLocationX: gesture.location.x, width: width, range: range, step: step) {
                            value = newValue
                        }
                    }
                    .onEnded { _ in
                        isDragging = false
                    }
            )
        }
    }

    // MARK: - Pure helpers (testable without rendering)

    /// Kẹp `value` vào `range`; giá trị không hợp lệ (NaN/∞) rơi về `lowerBound` thay vì lan NaN ra UI.
    static func clampedValue(_ value: Double, in range: ClosedRange<Double>) -> Double {
        guard value.isFinite else { return range.lowerBound }
        return min(max(value, range.lowerBound), range.upperBound)
    }

    /// Tỷ lệ phần trăm (0...1) của thanh trượt đã được tô.
    /// Range rỗng (`upper == lower`) trả về 0 thay vì NaN.
    static func fillFraction(value: Double, range: ClosedRange<Double>) -> Double {
        let span = range.upperBound - range.lowerBound
        guard span.isFinite, span > 0 else { return 0 }
        let ratio = (clampedValue(value, in: range) - range.lowerBound) / span
        guard ratio.isFinite else { return 0 }
        return min(max(ratio, 0), 1)
    }

    /// `step` hợp lệ để chia; 0/NaN/∞ thành 0 (không bước).
    static func normalizedStep(_ step: Double) -> Double {
        guard step.isFinite, step > 0 else { return 0 }
        return step
    }

    /// Bước `value` thêm `delta` mà vẫn nằm trong `range`.
    static func steppedValue(_ value: Double, delta: Double, range: ClosedRange<Double>) -> Double {
        clampedValue(clampedValue(value, in: range) + delta, in: range)
    }

    /// Giá trị ứng với vị trí kéo `x` trên thanh rộng `width`, đã bám `step`.
    /// Trả về nil khi `width <= 0` (không có hình học để quy đổi).
    static func dragValue(atLocationX x: CGFloat, width: CGFloat, range: ClosedRange<Double>, step: Double) -> Double? {
        guard width.isFinite, width > 0, x.isFinite else { return nil }
        let clampedX = min(max(x, 0), width)
        let ratio = Double(clampedX / width)
        let rawValue = range.lowerBound + ratio * (range.upperBound - range.lowerBound)
        let snapped = normalizedStep(step) > 0 ? (rawValue / normalizedStep(step)).rounded() * normalizedStep(step) : rawValue
        return clampedValue(snapped.isFinite ? snapped : rawValue, in: range)
    }
}
