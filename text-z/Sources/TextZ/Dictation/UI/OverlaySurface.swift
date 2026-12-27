import AppzUI
import SwiftUI

/// Nền kính nổi thích ứng sáng/tối (kiểu Obsidian Glass trên Dark Mode, frosted pearl trên Light Mode).
struct OverlayGlassBackground: View {
    let isCapsule: Bool
    @Environment(\.colorScheme) private var colorScheme

    private var tintFill: Color {
        colorScheme == .dark ? Color.black.opacity(0.62) : Color.white.opacity(0.78)
    }

    private var borderStroke: Color {
        colorScheme == .dark ? Color.white.opacity(0.14) : Color.black.opacity(0.10)
    }

    private var topHighlight: Color {
        colorScheme == .dark ? Color.white.opacity(0.12) : Color.white.opacity(0.65)
    }

    private var borderGradient: LinearGradient {
        LinearGradient(
            colors: [topHighlight, borderStroke, borderStroke.opacity(0.6)],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    private var cornerRadius: CGFloat {
        isCapsule ? DictationMetrics.overlayCompactHeight / 2 : DictationMetrics.overlayCornerRadius
    }

    var body: some View {
        // Dùng một `RoundedRectangle` duy nhất để bo góc morph mượt thay vì đổi identity giữa Capsule và RoundedRectangle.
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        shape
            .fill(.ultraThinMaterial)
            .overlay(shape.fill(tintFill))
            .overlay(shape.strokeBorder(borderGradient, lineWidth: 0.75))
    }
}

/// Chấm trạng thái ghi âm với vòng hào quang pulse nhẹ khi đang thu; xám phẳng khi tạm dừng.
struct OverlayPulseDot: View {
    let color: Color
    let isAnimating: Bool
    let date: Date

    var body: some View {
        let wave = isAnimating ? 0.5 + 0.5 * sin(date.timeIntervalSinceReferenceDate * 4.5) : 0
        ZStack {
            Circle()
                .fill(color.opacity(isAnimating ? 0.16 + 0.16 * wave : 0))
                .frame(width: DictationMetrics.overlayDotHaloSize, height: DictationMetrics.overlayDotHaloSize)
                .scaleEffect(isAnimating ? 0.85 + 0.25 * wave : 1)
            Circle()
                .fill(isAnimating ? color : Color.secondary.opacity(0.55))
                .frame(width: DictationMetrics.overlayDotSize, height: DictationMetrics.overlayDotSize)
        }
        .frame(width: DictationMetrics.overlayDotHaloSize, height: DictationMetrics.overlayDotHaloSize)
        .accessibilityHidden(true)
    }
}

/// Waveform 11 vạch dạng đường cong chuông (giữa cao hơn hai biên), phản hồi mượt theo RMS micro thật.
struct OverlayWaveform: View {
    let level: Float
    let isPaused: Bool
    let date: Date

    private static let envelopes: [CGFloat] = [0.35, 0.52, 0.72, 0.88, 0.96, 1.0, 0.96, 0.88, 0.72, 0.52, 0.35]

    var body: some View {
        let count = DictationMetrics.overlayWaveformBarCount
        let phase = date.timeIntervalSinceReferenceDate * 6.5
        let effectiveLevel = isPaused ? 0 : CGFloat(min(1, max(0, level)))
        let span = DictationMetrics.overlayWaveformMaxHeight - DictationMetrics.overlayWaveformMinHeight

        HStack(alignment: .center, spacing: DictationMetrics.overlayWaveformSpacing) {
            ForEach(0 ..< count, id: \.self) { index in
                let envelope = Self.envelopes[index]
                let ripple = isPaused ? 0 : (0.5 + 0.5 * sin(phase + Double(index) * 0.72))
                let dynamic = effectiveLevel * envelope * (0.55 + 0.45 * CGFloat(ripple))
                let idleBreath = isPaused ? 0 : (0.06 * envelope * CGFloat(ripple))
                let height = DictationMetrics.overlayWaveformMinHeight + span * min(1, dynamic + idleBreath)
                Capsule(style: .continuous)
                    .fill(isPaused ? Color.secondary.opacity(0.35) : Color.primary.opacity(0.72 + 0.25 * Double(envelope)))
                    .frame(width: DictationMetrics.overlayWaveformBarWidth, height: max(DictationMetrics.overlayWaveformMinHeight, height))
            }
        }
        .frame(height: DictationMetrics.overlayWaveformMaxHeight)
        .accessibilityHidden(true)
    }
}

/// 3 chấm nhịp chuyển động cho capsule `.processing`.
struct OverlayProcessingDots: View {
    let tint: Color
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // Giảm chuyển động: đứng yên ở pha giữa, không chạy TimelineView liên tục.
        let interval: TimeInterval = reduceMotion ? 1.0 : 0.08
        TimelineView(.periodic(from: .now, by: interval)) { context in
            let phase = reduceMotion ? 0.0 : context.date.timeIntervalSinceReferenceDate * 5.0
            HStack(spacing: 4) {
                ForEach(0 ..< 3, id: \.self) { index in
                    let wave = 0.5 + 0.5 * sin(phase - Double(index) * 0.9)
                    Circle()
                        .fill(tint.opacity(0.45 + 0.55 * wave))
                        .frame(width: 6, height: 6)
                        .scaleEffect(0.78 + 0.30 * wave)
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// Nút tròn điều khiển gọn (>= 24pt) với nền hover nhẹ và nhãn VoiceOver đầy đủ.
struct OverlayCircleButton: View {
    let systemName: String
    let label: String
    var tint: Color = .primary
    var prominentFill: Color?
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(prominentFill != nil ? Color.white : tint.opacity(isHovered ? 1 : 0.82))
                .frame(width: DictationMetrics.overlayControlButtonSize, height: DictationMetrics.overlayControlButtonSize)
                .background(backgroundCircle)
        }
        .buttonStyle(.plain)
        .frame(width: DictationMetrics.overlayControlButtonSize, height: DictationMetrics.overlayControlButtonSize)
        .onHover { isHovered = $0 }
        .accessibilityLabel(label)
    }

    private var backgroundCircle: some View {
        Circle()
            .fill(fillColor)
    }

    private var fillColor: Color {
        if let prominentFill {
            return prominentFill.opacity(isHovered ? 1 : 0.86)
        }
        return Color.primary.opacity(isHovered ? 0.14 : 0.07)
    }
}

/// Badge engine nhỏ gọn (vd "Gemini", "Groq", "Apple").
struct OverlayEngineBadge: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Capsule(style: .continuous).fill(Color.primary.opacity(0.08)))
            .accessibilityLabel(text)
    }
}
