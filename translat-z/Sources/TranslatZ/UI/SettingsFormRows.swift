import AppzHotKey
import AppzUI
import SwiftUI

struct SettingsSectionTitle: View {
    let title: String

    var body: some View {
        Text(title)
            .font(.system(size: 13, weight: .bold))
            .foregroundColor(.primary)
    }
}

struct SettingsInfoRow: View {
    let text: String

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "info.circle")
                .font(.system(size: 11))
                .foregroundColor(.secondary)
            Text(text)
                .font(.system(size: 11))
                .foregroundColor(.secondary)
        }
        .padding(.horizontal, 4)
    }
}

struct HotkeyToggleSettingRow: View {
    let title: String
    var subtitle: String?
    var icon: String?
    @Binding var isOn: Bool
    @Binding var text: String
    let shortcut: AppzShortcut?

    var body: some View {
        AppzSettingsRow(title: title, subtitle: subtitle, icon: icon) {
            HStack(spacing: 8) {
                ShortcutCaptureField(shortcutText: $text)
                    .frame(width: 140, height: 24)
                    .disabled(!isOn)

                Toggle("", isOn: $isOn)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
            }
        }
        .opacity(isOn ? 1.0 : 0.55)
    }
}

struct ShortcutSettingRow: View {
    let title: String
    var subtitle: String?
    var icon: String?
    @Binding var text: String
    let shortcut: AppzShortcut?
    var allowsClearing: Bool = false

    var body: some View {
        AppzSettingsRow(title: title, subtitle: subtitle, icon: icon) {
            ShortcutCaptureField(shortcutText: $text, allowsClearing: allowsClearing)
                .frame(width: 140, height: 24)
        }
    }
}

struct SecondsSliderSettingRow: View {
    let title: String
    var subtitle: String?
    var icon: String?
    @Binding var value: Double
    let range: ClosedRange<Double>
    var step: Double = 1

    var body: some View {
        AppzSettingsRow(title: title, subtitle: subtitle, icon: icon) {
            HStack(spacing: 8) {
                CapsuleSlider(value: $value, range: range, step: step)
                    .frame(width: 140, height: 16)

                Text(formattedSeconds)
                    .font(.system(.body, design: .monospaced))
                    .fontWeight(.semibold)
                    .frame(width: 44, alignment: .trailing)
            }
        }
    }

    private var formattedSeconds: String {
        if value == 0 {
            return "Off"
        }
        if step < 1 {
            return String(format: "%.1fs", value)
        }
        return "\(Int(value))s"
    }
}

struct NumberSliderSettingRow: View {
    let title: String
    var subtitle: String?
    var icon: String?
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    let suffix: String

    var body: some View {
        AppzSettingsRow(title: title, subtitle: subtitle, icon: icon) {
            HStack(spacing: 8) {
                CapsuleSlider(value: $value, range: range, step: step)
                    .frame(width: 140, height: 16)

                Text("\(Int(value)) \(suffix)")
                    .font(.system(.body, design: .monospaced))
                    .fontWeight(.semibold)
                    .frame(width: 68, alignment: .trailing)
            }
        }
    }
}
