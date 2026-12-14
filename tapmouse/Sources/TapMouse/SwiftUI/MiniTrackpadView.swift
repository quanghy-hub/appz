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
        // #27: single Core catalog rect.
        guard let rect = position.miniTrackpadRect else { return nil }
        return CGRect(x: CGFloat(rect.x) * w, y: CGFloat(rect.y) * h, width: CGFloat(rect.w) * w, height: CGFloat(rect.h) * h)
    }
}
