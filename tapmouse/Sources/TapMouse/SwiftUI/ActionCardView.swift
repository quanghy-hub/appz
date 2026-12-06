import SwiftUI
import TapMouseCore

// MARK: - ActionCardView

struct ActionCardView<Content: View>: View {
    var isSelected: Bool
    @ViewBuilder let content: () -> Content

    var body: some View {
        content()
            .padding(.horizontal, 10)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(isSelected ? Color.accentColor.opacity(0.12) : Color(nsColor: .controlBackgroundColor).opacity(0.65))
            )
            .frame(width: 232)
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
        Button(action: action) {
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
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("\(button.displayName), \(actionSummary)"))
        .accessibilityValue(Text(layer.enabled ? "Hold modifier enabled" : "Hold modifier off"))
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    private var actionSummary: String {
        Self.actionSummary(layer: layer, profile: actionProfile)
    }

    static func actionSummary(layer: HoldLayer, profile: ButtonActionProfile) -> String {
        let activeHoldShortcuts = layer.activeMappings.count
        if activeHoldShortcuts > 0 {
            let label = activeHoldShortcuts == 1 ? "shortcut" : "shortcuts"
            return "\(activeHoldShortcuts) hold \(label)"
        }
        let activeActions = profile.activeMappings.count
        if activeActions > 0 {
            let label = activeActions == 1 ? "action" : "actions"
            return "\(activeActions) click \(label)"
        }
        return "No actions"
    }
}

/// Hàng sidebar không tự vẽ nền: để `List` của macOS lo phần highlight và căn hàng.
struct PrimaryRowLabel: View {
    let button: MouseButton
    let layer: HoldLayer
    let actionProfile: ButtonActionProfile

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(button.displayName)
                .font(.system(size: 14, weight: .bold))

            if layer.enabled {
                Text("Hold Modifier")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(Color(nsColor: .controlAccentColor))
            }

            Text(PrimaryCardView.actionSummary(layer: layer, profile: actionProfile))
                .font(.system(size: 12))
                .foregroundColor(.secondary)
                .lineLimit(1)
        }
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
