import AppzUI
import SwiftUI
import TapMouseCore

// MARK: - Row Components

/// Shared widths for a settings row: the label can shrink, the action slot prefers its standard
/// width but gives space back on narrow windows instead of clipping the row.
private enum RowLayout {
    static let labelMinWidth = AppzSettingsMetrics.rowLabelWidth * 2 / 3
    static let labelIdealWidth = AppzSettingsMetrics.rowLabelWidth
    static let labelMaxWidth = AppzSettingsMetrics.rowLabelWidth

    static let actionSlotMinWidth = AppzSettingsMetrics.rowLabelWidth
    static let actionSlotIdealWidth = AppzPanelMetrics.actionSlotWidth
    static let actionSlotMaxWidth = AppzPanelMetrics.actionSlotWidth

    static let horizontalPadding = AppzSettingsMetrics.rowSpacing
    static let verticalPadding = AppzSettingsMetrics.rowSpacing

    /// Hit target tối thiểu cho icon button trong slot (AGENTS.md: >= 24pt).
    static let affordanceHitSize: CGFloat = 24
}

struct RowContainer<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        HStack(spacing: AppzSettingsMetrics.rowSpacing) {
            content()
        }
        .padding(.horizontal, RowLayout.horizontalPadding)
        .padding(.vertical, RowLayout.verticalPadding)
        .background(
            RoundedRectangle(cornerRadius: AppzSettingsMetrics.cardCornerRadius)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.35))
        )
    }
}

/// Action/shortcut slot; the clear, reset and disabled affordances live inside the slot.
struct RowActionSlotView: View {
    let isEnabled: Bool
    let actionText: String?
    var defaultText: String?
    let placeholder: String
    let onRecord: () -> Void
    let onClear: (() -> Void)?
    var onReset: (() -> Void)?

    @State private var isHovered = false

    private var displayedText: String {
        if let actionText {
            return actionText
        }
        if let defaultText {
            return defaultText
        }
        return isEnabled ? placeholder : "Tắt"
    }

    private var displayedIcon: String {
        if actionText != nil {
            return "keyboard"
        }
        if defaultText != nil {
            return "arrow.counterclockwise"
        }
        return isEnabled ? "plus.circle" : "power"
    }

    var body: some View {
        HStack(spacing: AppzSettingsMetrics.rowSpacing) {
            Button(action: onRecord) {
                HStack(spacing: AppzSettingsMetrics.rowSpacing) {
                    Image(systemName: displayedIcon)
                        .font(AppzSettingsMetrics.captionFont)

                    Text(displayedText)
                        .font(AppzSettingsMetrics.subtitleFont.weight(actionText != nil ? .medium : .regular))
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
                slotAffordance(
                    icon: "xmark.circle.fill",
                    help: "Xoá phím tắt",
                    accessibilityLabel: "Xoá phím tắt",
                    action: onClear
                )
            } else if defaultText != nil, let onReset {
                slotAffordance(
                    icon: "arrow.counterclockwise",
                    help: "Đặt lại mặc định",
                    accessibilityLabel: "Đặt lại mặc định",
                    action: onReset
                )
            }
        }
        .padding(.horizontal, RowLayout.horizontalPadding)
        .frame(
            minWidth: RowLayout.actionSlotMinWidth,
            idealWidth: RowLayout.actionSlotIdealWidth,
            maxWidth: RowLayout.actionSlotMaxWidth,
            minHeight: AppzPanelMetrics.actionSlotHeight,
            idealHeight: AppzPanelMetrics.actionSlotHeight,
            maxHeight: AppzPanelMetrics.actionSlotHeight
        )
        .background(
            RoundedRectangle(cornerRadius: AppzSettingsMetrics.cardCornerRadius)
                .fill(
                    isEnabled
                        ? Color(nsColor: .controlBackgroundColor).opacity(isHovered ? 0.95 : 0.75)
                        : Color(nsColor: .controlBackgroundColor).opacity(0.3)
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: AppzSettingsMetrics.cardCornerRadius)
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

    private func slotAffordance(
        icon: String,
        help: String,
        accessibilityLabel: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(AppzSettingsMetrics.captionFont)
                .foregroundColor(.secondary)
                .frame(width: RowLayout.affordanceHitSize, height: RowLayout.affordanceHitSize)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(Text(accessibilityLabel))
    }

    private var accessibilityLabel: String {
        if let actionText {
            return "Phím tắt: \(actionText)"
        }
        if let defaultText {
            return defaultText
        }
        return isEnabled ? placeholder : "Tắt"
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
                    .frame(
                        minWidth: RowLayout.labelMinWidth,
                        idealWidth: RowLayout.labelIdealWidth,
                        maxWidth: RowLayout.labelMaxWidth,
                        alignment: .leading
                    )
            }
            .toggleStyle(.checkbox)

            Spacer(minLength: AppzSettingsMetrics.rowSpacing)

            RowActionSlotView(
                isEnabled: isEnabled,
                actionText: actionText,
                placeholder: "Thêm phím tắt",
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
                set: { newValue in
                    // Never turn the row on with a catalog default the user did not record.
                    if newValue, mapping.effectiveAction == nil,
                       TrackpadGestureCatalog.defaultAction(for: definition.gesture) != nil
                    {
                        recordAction()
                    } else {
                        toggleAction(newValue)
                    }
                }
            )) {
                GestureCueView(
                    fingerCount: definition.gesture.fingerCount,
                    kind: definition.gesture.kind,
                    edgeScope: definition.gesture.edgeScope
                )
                .frame(
                    minWidth: RowLayout.labelMinWidth,
                    idealWidth: RowLayout.labelIdealWidth,
                    maxWidth: RowLayout.labelMaxWidth,
                    alignment: .leading
                )
            }
            .toggleStyle(.checkbox)
            .accessibilityLabel(Text(accessibilityText))
            .accessibilityValue(mapping.enabled ? "Bật" : "Tắt")
            .help(definition.detail.isEmpty ? definition.gesture.displayName : definition.detail)

            Spacer(minLength: AppzSettingsMetrics.rowSpacing)

            if mapping.enabled, !canRun {
                Label("Không chạy được", systemImage: "exclamationmark.triangle.fill")
                    .font(AppzSettingsMetrics.captionFont)
                    .foregroundColor(.orange)
                    .help("Cử chỉ này cần chế độ bắt Private Raw Touch để chạy.")
                    .accessibilityLabel(Text("Không chạy được: cần chế độ bắt Private Raw Touch"))
            }

            let explicitAction = mapping.effectiveAction
            let catalogDefault = explicitAction == nil
                ? TrackpadGestureCatalog.defaultAction(for: definition.gesture)
                : nil
            let defaultText = catalogDefault.map { "Mặc định: \($0.displayString())" }

            RowActionSlotView(
                isEnabled: mapping.enabled,
                actionText: explicitAction?.displayString(),
                defaultText: defaultText,
                placeholder: "Thêm phím tắt",
                onRecord: recordAction,
                onClear: explicitAction != nil ? clearAction : nil,
                onReset: defaultText != nil ? clearAction : nil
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
