import AppzUI
import SwiftUI
import TapMouseCore

// MARK: - Row Components

struct RowContainer<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        HStack(spacing: 10) {
            content()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: AppzSettingsMetrics.cardCornerRadius)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.35))
        )
    }
}

/// Fixed-size action/shortcut slot; the clear ("x") and disabled affordances live inside the slot.
struct RowActionSlotView: View {
    let isEnabled: Bool
    let actionText: String?
    let placeholder: String
    let onRecord: () -> Void
    let onClear: (() -> Void)?

    @State private var isHovered = false

    private var displayedText: String {
        actionText ?? (isEnabled ? placeholder : "Off")
    }

    var body: some View {
        HStack(spacing: 4) {
            Button(action: onRecord) {
                HStack(spacing: 6) {
                    Image(systemName: actionText == nil ? (isEnabled ? "plus.circle" : "power") : "keyboard")
                        .font(.system(size: 11))

                    Text(displayedText)
                        .font(.system(size: 12, weight: actionText != nil ? .medium : .regular))
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .foregroundColor(actionText != nil ? .primary : .secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!isEnabled)
            .accessibilityLabel(Text(accessibilityLabel))

            if actionText != nil, let onClear {
                Button(action: onClear) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                        .frame(width: 20, height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Clear Shortcut")
                .accessibilityLabel(Text("Clear Shortcut"))
            }
        }
        .padding(.horizontal, 10)
        .frame(width: AppzPanelMetrics.actionSlotWidth, height: AppzPanelMetrics.actionSlotHeight)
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
        .opacity(isEnabled ? 1 : 0.6)
        .onHover { hovering in
            isHovered = hovering
        }
    }

    private var accessibilityLabel: String {
        if let actionText {
            return "Shortcut: \(actionText)"
        }
        return isEnabled ? placeholder : "Off"
    }
}

/// One checkbox + shortcut slot row, shared by mouse buttons, wheel inputs and button triggers.
struct ShortcutMappingRowView: View {
    let title: String
    let isEnabled: Bool
    let actionText: String?
    let toggleAction: @MainActor (Bool) -> Void
    let recordAction: () -> Void
    let clearAction: () -> Void

    var body: some View {
        RowContainer {
            Toggle(isOn: Binding(
                get: { isEnabled },
                set: toggleAction
            )) {
                Text(title)
                    .font(AppzSettingsMetrics.subtitleFont)
                    .lineLimit(1)
                    .frame(width: AppzSettingsMetrics.rowLabelWidth, alignment: .leading)
            }
            .toggleStyle(.checkbox)

            Spacer(minLength: 8)

            RowActionSlotView(
                isEnabled: isEnabled,
                actionText: actionText,
                placeholder: "Add Shortcut",
                onRecord: recordAction,
                onClear: actionText != nil ? clearAction : nil
            )
        }
    }
}

struct TrackpadGestureRowView: View {
    let definition: TrackpadGestureDefinition
    let mapping: TrackpadGestureMapping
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
                GestureCueView(
                    fingerCount: definition.gesture.fingerCount,
                    kind: definition.gesture.kind,
                    edgeScope: definition.gesture.edgeScope
                )
                .frame(width: AppzSettingsMetrics.rowLabelWidth, alignment: .leading)
            }
            .toggleStyle(.checkbox)
            .accessibilityLabel(Text(accessibilityText))
            .accessibilityValue(mapping.enabled ? "On" : "Off")
            .help(definition.detail.isEmpty ? definition.gesture.displayName : definition.detail)

            Spacer(minLength: 8)

            if mapping.enabled, !canRun {
                Label("Can't run", systemImage: "exclamationmark.triangle.fill")
                    .font(AppzSettingsMetrics.captionFont)
                    .foregroundColor(.orange)
                    .help("This gesture needs Private Raw Touch capture to run.")
                    .accessibilityLabel(Text("Can't run: needs Private Raw Touch capture"))
            }

            let action = mapping.effectiveAction ?? TrackpadGestureCatalog.defaultAction(for: definition.gesture)

            RowActionSlotView(
                isEnabled: mapping.enabled,
                actionText: action?.displayString(),
                placeholder: "Add Shortcut",
                onRecord: recordAction,
                onClear: mapping.effectiveAction != nil ? clearAction : nil
            )
        }
    }

    /// Full name + description stay available to VoiceOver even though the cue replaces the text.
    private var accessibilityText: String {
        definition.detail.isEmpty
            ? definition.gesture.displayName
            : "\(definition.gesture.displayName). \(definition.detail)"
    }
}
