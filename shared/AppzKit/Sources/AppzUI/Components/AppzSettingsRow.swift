import SwiftUI
import AppKit

public struct AppzSettingsRow<Control: View>: View {
    public var title: String
    public var subtitle: String?
    public var icon: String?
    @ViewBuilder public var control: () -> Control

    public init(
        title: String,
        subtitle: String? = nil,
        icon: String? = nil,
        @ViewBuilder control: @escaping () -> Control
    ) {
        self.title = title
        self.subtitle = subtitle
        self.icon = icon
        self.control = control
    }

    public var body: some View {
        HStack(spacing: 12) {
            if let icon = icon, !icon.isEmpty {
                Image(systemName: icon)
                    .font(.system(size: 13))
                    .foregroundColor(.secondary)
                    .frame(width: 20, alignment: .center)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.primary)
                if let subtitle = subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 10))
                        .foregroundColor(.secondary)
                }
            }

            Spacer(minLength: 16)

            control()
        }
        .padding(.vertical, 7)
    }
}

public struct AppzSettingsDivider: View {
    public init() {}

    public var body: some View {
        Divider()
            .opacity(0.4)
    }
}
