import AppzUI
import SwiftUI
import TapMouseCore

// MARK: - GestureCueView

/// Compact visual cue for a trackpad gesture: finger-count badge + gesture/direction glyph,
/// plus a miniature trackpad with the active edge zone for edge gestures.
///
/// The containing row keeps the full human-readable description for accessibility and the hover
/// tooltip, so the cue itself is decorative and hidden from assistive technologies.
struct GestureCueView: View {
    let fingerCount: TrackpadFingerCount
    let kind: TrackpadGestureKind
    /// Direction/zone scope of an edge-scoped gesture (`TrackpadGestureID.edgeScope`).
    let edgeScope: TrackpadGestureKind?

    init(fingerCount: TrackpadFingerCount, kind: TrackpadGestureKind, edgeScope: TrackpadGestureKind? = nil) {
        self.fingerCount = fingerCount
        self.kind = kind
        self.edgeScope = edgeScope
    }

    var body: some View {
        HStack(spacing: AppzSettingsMetrics.rowSpacing) {
            GestureFingerBadge(fingerCount: fingerCount)

            HStack(spacing: 1) {
                Image(systemName: symbol)
                    .font(.system(size: 15, weight: .semibold))
                if motionKind == .doubleTap {
                    Text("2")
                        .font(AppzSettingsMetrics.captionFont.weight(.bold))
                        .baselineOffset(5)
                }
            }
            .frame(width: 20, alignment: .center)

            if let zoneKind {
                GestureEdgeZoneHint(kind: zoneKind)
            }
        }
        .foregroundColor(.secondary)
        .accessibilityHidden(true)
    }

    /// The kind whose direction/position the cue draws: the edge scope when present, else the kind.
    private var motionKind: TrackpadGestureKind {
        edgeScope ?? kind
    }

    private var symbol: String {
        Self.symbols[motionKind] ?? "hand.tap"
    }

    /// Edge gestures (and edge-scoped rows) get a miniature trackpad with the zone highlighted.
    private var zoneKind: TrackpadGestureKind? {
        edgeScope != nil ? kind : (kind.category == .edge ? kind : nil)
    }

    private static let symbols: [TrackpadGestureKind: String] = [
        .tap: "hand.tap",
        .doubleTap: "hand.tap",
        .cornerTap: "hand.tap",
        .longPress: "hand.press",
        .forceClick: "cursorarrow",
        .drag: "hand.draw",
        .scrollUp: "arrow.up",
        .scrollDown: "arrow.down",
        .scrollLeft: "arrow.left",
        .scrollRight: "arrow.right",
        .swipeUp: "arrow.up",
        .swipeDown: "arrow.down",
        .swipeLeft: "arrow.left",
        .swipeRight: "arrow.right",
        .edgeSwipeUp: "arrow.up",
        .edgeSwipeDown: "arrow.down",
        .edgeSwipeLeft: "arrow.left",
        .edgeSwipeRight: "arrow.right",
        .leftEdgeForceTop: "cursorarrow",
        .leftEdgeForceMiddle: "cursorarrow",
        .leftEdgeForceBottom: "cursorarrow",
        .rightEdgeForceTop: "cursorarrow",
        .rightEdgeForceMiddle: "cursorarrow",
        .rightEdgeForceBottom: "cursorarrow",
        .topEdgeForceLeft: "cursorarrow",
        .topEdgeForceCenterLeft: "cursorarrow",
        .topEdgeForceCenterRight: "cursorarrow",
        .topEdgeForceRight: "cursorarrow",
        .bottomEdgeForceLeft: "cursorarrow",
        .bottomEdgeForceCenterLeft: "cursorarrow",
        .bottomEdgeForceCenterRight: "cursorarrow",
        .bottomEdgeForceRight: "cursorarrow"
    ]
}

// MARK: - GestureFingerBadge

/// Fixed-width dots (one per supported finger count) so rows line up: filled = this gesture's count.
private struct GestureFingerBadge: View {
    let fingerCount: TrackpadFingerCount

    private let dotSize: CGFloat = 5
    private let dotSpacing: CGFloat = 2

    var body: some View {
        let slots = TrackpadFingerCount.allCases.count
        HStack(spacing: dotSpacing) {
            ForEach(0 ..< slots, id: \.self) { index in
                Circle()
                    .fill(Color.secondary.opacity(index < fingerCount.rawValue ? 0.85 : 0.22))
                    .frame(width: dotSize, height: dotSize)
            }
        }
        .frame(
            width: CGFloat(slots) * dotSize + CGFloat(slots - 1) * dotSpacing,
            alignment: .leading
        )
    }
}

// MARK: - GestureEdgeZoneHint

/// Tiny trackpad outline with the relevant edge/zone filled in, so the starting position is obvious.
private struct GestureEdgeZoneHint: View {
    let kind: TrackpadGestureKind

    private let hintSize = CGSize(width: 16, height: 12)

    var body: some View {
        RoundedRectangle(cornerRadius: 2)
            .fill(Color.secondary.opacity(0.10))
            .overlay(
                RoundedRectangle(cornerRadius: 2)
                    .strokeBorder(Color.secondary.opacity(0.45), lineWidth: 0.7)
            )
            .overlay {
                // #27: zone rect from the single Core catalog.
                if let rect = kind.miniTrackpadRect {
                    GeometryReader { proxy in
                        Rectangle()
                            .fill(Color.accentColor.opacity(0.8))
                            .frame(width: CGFloat(rect.w) * proxy.size.width, height: CGFloat(rect.h) * proxy.size.height)
                            .position(x: (CGFloat(rect.x) + CGFloat(rect.w) / 2) * proxy.size.width,
                                      y: (CGFloat(rect.y) + CGFloat(rect.h) / 2) * proxy.size.height)
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 2))
            .frame(width: hintSize.width, height: hintSize.height)
    }
}
