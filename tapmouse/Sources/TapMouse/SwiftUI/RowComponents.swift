import AppzUI
import SwiftUI
import TapMouseCore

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

/// Fixed-size action/shortcut slot; the clear ("x") and "Disabled" affordances live inside the slot.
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
            .accessibilityLabel(Text(actionText.map { "Shortcut: \($0)" } ?? placeholder))

            if actionText != nil, let onClear, isEnabled {
                Button(action: onClear) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
                .help("Clear Shortcut")
                .accessibilityLabel(Text("Clear Shortcut"))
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
            .accessibilityValue(mapping.enabled ? "On" : "Off")

            Spacer()

            if mapping.enabled, !canRun {
                Text("Needs Private Raw Touch")
                    .font(.system(size: 11))
                    .foregroundColor(.orange)
                    .accessibilityLabel(Text("Needs Private Raw Touch to run"))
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
