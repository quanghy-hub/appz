import SwiftUI
import TapMouseCore

// MARK: - TrackpadFingerCardView

struct TrackpadFingerCardView: View {
    let fingerCount: TrackpadFingerCount
    let activeCount: Int
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ActionCardView(isSelected: isSelected) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(fingerCount.displayName)
                        .font(.system(size: 14, weight: .bold))

                    Text(statusText)
                        .font(.system(size: 12))
                        .foregroundColor(activeCount > 0 ? .primary : .secondary)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("\(fingerCount.displayName), \(statusText)"))
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    private var statusText: String {
        activeCount > 0 ? "\(activeCount) active" : "None active"
    }
}

// MARK: - SpecialPositionCardView

struct SpecialPositionCardView: View {
    let definition: TrackpadGestureDefinition
    let captureMode: TrackpadCaptureMode
    let activeGestureCount: Int
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ActionCardView(isSelected: isSelected) {
                HStack(spacing: 8) {
                    MiniTrackpadView(position: definition.gesture.kind)
                        .frame(width: 42, height: 32)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(definition.gesture.kind.displayName)
                            .font(.system(size: 14, weight: .bold))

                        Text(statusText)
                            .font(.system(size: 12))
                            .foregroundColor(activeGestureCount > 0 ? .primary : .secondary)
                    }
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("\(definition.gesture.kind.displayName), \(statusText)"))
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    private var statusText: String {
        activeGestureCount > 0 ? "\(activeGestureCount) active" : "None active"
    }
}
