import SwiftUI
import TapMouseCore

// MARK: - MiniTrackpadView

struct MiniTrackpadView: View {
    let position: TrackpadGestureKind

    var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width
            let h = proxy.size.height

            ZStack {
                RoundedRectangle(cornerRadius: 4)
                    .fill(Color(nsColor: .windowBackgroundColor))
                    .overlay(
                        RoundedRectangle(cornerRadius: 4)
                            .stroke(Color.secondary.opacity(0.3), lineWidth: 1)
                    )

                if let rect = highlightRect(w: w, h: h) {
                    Rectangle()
                        .fill(Color.accentColor.opacity(0.5))
                        .frame(width: rect.width, height: rect.height)
                        .position(x: rect.midX, y: rect.midY)
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                }
            }
        }
        .accessibilityHidden(true)
    }

    private func highlightRect(w: CGFloat, h: CGFloat) -> CGRect? {
        switch position {
        case .leftEdgeForceTop: CGRect(x: 0, y: 0, width: w * 0.25, height: h * 0.5)
        case .leftEdgeForceBottom: CGRect(x: 0, y: h * 0.5, width: w * 0.25, height: h * 0.5)
        case .topEdgeForceLeft: CGRect(x: 0, y: 0, width: w * 0.33, height: h * 0.25)
        case .topEdgeForceCenterLeft: CGRect(x: w * 0.33, y: 0, width: w * 0.34, height: h * 0.25)
        case .topEdgeForceRight: CGRect(x: w * 0.67, y: 0, width: w * 0.33, height: h * 0.25)
        case .bottomEdgeForceLeft: CGRect(x: 0, y: h * 0.75, width: w * 0.33, height: h * 0.25)
        case .bottomEdgeForceCenterLeft: CGRect(x: w * 0.33, y: h * 0.75, width: w * 0.34, height: h * 0.25)
        case .bottomEdgeForceRight: CGRect(x: w * 0.67, y: h * 0.75, width: w * 0.33, height: h * 0.25)
        default: nil
        }
    }
}
