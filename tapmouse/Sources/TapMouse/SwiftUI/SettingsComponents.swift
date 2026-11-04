import AppzUI
import SwiftUI
import TapMouseCore

// MARK: - ActionCardView

struct ActionCardView<Content: View>: View {
    var isSelected: Bool
    @ViewBuilder let content: () -> Content

    var body: some View {
        content()
            .padding(EdgeInsets(top: 7, leading: 8, bottom: 7, trailing: 8))
            .frame(width: 232, height: 64, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(isSelected ? Color.accentColor.opacity(0.12) : Color(nsColor: .controlBackgroundColor).opacity(0.65))
            )
            .contentShape(Rectangle())
    }
}

// MARK: - PrimaryCardView

struct PrimaryCardView: View {
    let button: MouseButton
    let layer: HoldLayer
    let actionProfile: ButtonActionProfile
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        ActionCardView(isSelected: isSelected) {
            VStack(alignment: .leading, spacing: 2) {
                Text(button.displayName)
                    .font(.system(size: 14, weight: .bold))

                if layer.enabled {
                    Text("Hold Modifier")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(Color(nsColor: .controlAccentColor))
                }

                Text(actionSummary)
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
        }
        .onTapGesture(perform: action)
    }

    private var actionSummary: String {
        let activeHoldShortcuts = layer.activeMappings.count
        if activeHoldShortcuts > 0 {
            let label = activeHoldShortcuts == 1 ? "shortcut" : "shortcuts"
            return "\(activeHoldShortcuts) hold \(label)"
        }
        let activeActions = actionProfile.activeMappings.count
        if activeActions > 0 {
            let label = activeActions == 1 ? "action" : "actions"
            return "\(activeActions) click \(label)"
        }
        return "No actions"
    }
}

// MARK: - TrackpadFingerCardView

struct TrackpadFingerCardView: View {
    let fingerCount: TrackpadFingerCount
    let activeCount: Int
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        ActionCardView(isSelected: isSelected) {
            VStack(alignment: .leading, spacing: 2) {
                Text(fingerCount.displayName)
                    .font(.system(size: 14, weight: .bold))

                Text(activeCount > 0 ? "\(activeCount) active" : "None active")
                    .font(.system(size: 12))
                    .foregroundColor(activeCount > 0 ? .primary : .secondary)
            }
        }
        .onTapGesture(perform: action)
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
        ActionCardView(isSelected: isSelected) {
            HStack(spacing: 8) {
                MiniTrackpadView(position: definition.gesture.kind)
                    .frame(width: 42, height: 32)

                VStack(alignment: .leading, spacing: 2) {
                    Text(definition.gesture.kind.displayName)
                        .font(.system(size: 14, weight: .bold))

                    Text(activeGestureCount > 0 ? "\(activeGestureCount) active" : "None active")
                        .font(.system(size: 12))
                        .foregroundColor(activeGestureCount > 0 ? .primary : .secondary)
                }
            }
        }
        .onTapGesture(perform: action)
    }
}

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

// MARK: - Row Components

struct RowContainer<Content: View>: View {
    @ViewBuilder let content: () -> Content
    var body: some View {
        HStack(spacing: 8) {
            content()
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.55))
        .cornerRadius(6)
    }
}

/// Ô điều khiển hành động / phím tắt có kích thước cố định, dấu x và chữ Disabled đưa vào trong
struct RowActionSlotView: View {
    let isEnabled: Bool
    let actionText: String?
    let placeholder: String
    let onRecord: () -> Void
    let onClear: (() -> Void)?

    @State private var isHovered = false

    private let slotWidth: CGFloat = AppzPanelMetrics.actionSlotWidth
    private let slotHeight: CGFloat = AppzPanelMetrics.actionSlotHeight

    var body: some View {
        HStack(spacing: 6) {
            Button(action: onRecord) {
                Text(actionText ?? placeholder)
                    .font(.system(size: 12, weight: actionText != nil ? .medium : .regular))
                    .foregroundColor(actionText != nil ? .primary : .secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)

            if actionText != nil, let onClear, isEnabled {
                Button(action: onClear) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
                .help("Clear Shortcut")
            }
        }
        .padding(.horizontal, 10)
        .frame(width: slotWidth, height: slotHeight)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(
                    isEnabled
                        ? Color(nsColor: .controlBackgroundColor).opacity(isHovered ? 0.95 : 0.75)
                        : Color(nsColor: .controlBackgroundColor).opacity(0.3)
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .stroke(
                    isEnabled
                        ? (isHovered ? Color.accentColor.opacity(0.5) : Color(nsColor: .separatorColor).opacity(0.35))
                        : Color(nsColor: .separatorColor).opacity(0.18),
                    lineWidth: 1
                )
        )
        .onHover { hovering in
            isHovered = hovering
        }
    }
}

struct MappingRowView: View {
    let secondary: SecondaryInput
    let mapping: SecondaryMapping
    let toggleAction: @MainActor (Bool) -> Void
    let recordAction: () -> Void
    let clearAction: () -> Void

    var body: some View {
        RowContainer {
            Toggle(isOn: Binding(
                get: { mapping.enabled },
                set: toggleAction
            )) {
                Text(secondary.displayName)
                    .frame(width: 140, alignment: .leading)
            }
            .toggleStyle(.checkbox)

            Spacer()

            RowActionSlotView(
                isEnabled: mapping.enabled,
                actionText: mapping.effectiveAction?.displayString(),
                placeholder: "Record Shortcut",
                onRecord: recordAction,
                onClear: mapping.effectiveAction != nil ? clearAction : nil
            )
        }
    }
}

struct ButtonActionRowView: View {
    let trigger: ButtonTrigger
    let mapping: ButtonActionMapping
    let toggleAction: @MainActor (Bool) -> Void
    let recordAction: () -> Void
    let clearAction: () -> Void

    var body: some View {
        RowContainer {
            Toggle(isOn: Binding(
                get: { mapping.enabled },
                set: toggleAction
            )) {
                Text(trigger.displayName)
                    .frame(width: 140, alignment: .leading)
            }
            .toggleStyle(.checkbox)

            Spacer()

            RowActionSlotView(
                isEnabled: mapping.enabled,
                actionText: mapping.effectiveAction?.displayString(),
                placeholder: "Record Shortcut",
                onRecord: recordAction,
                onClear: mapping.effectiveAction != nil ? clearAction : nil
            )
        }
    }
}

struct TrackpadGestureRowView: View {
    let definition: TrackpadGestureDefinition
    let mapping: TrackpadGestureMapping
    let captureMode: TrackpadCaptureMode
    let canRun: Bool
    let toggleAction: @MainActor (Bool) -> Void
    let recordAction: () -> Void
    let clearAction: () -> Void

    var body: some View {
        RowContainer {
            Toggle(isOn: Binding(
                get: { mapping.enabled },
                set: toggleAction
            )) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(definition.gesture.displayName)
                    Text(definition.detail)
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                }
                .frame(width: 220, alignment: .leading)
            }
            .toggleStyle(.checkbox)

            Spacer()

            if mapping.enabled, !canRun {
                Text("Needs Private Raw Touch")
                    .font(.system(size: 11))
                    .foregroundColor(.orange)
            }

            let action = mapping.effectiveAction ?? TrackpadGestureCatalog.defaultAction(for: definition.gesture)

            RowActionSlotView(
                isEnabled: mapping.enabled,
                actionText: action?.displayString(),
                placeholder: "Record Shortcut",
                onRecord: recordAction,
                onClear: mapping.effectiveAction != nil ? clearAction : nil
            )
        }
    }
}
