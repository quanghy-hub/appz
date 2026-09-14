import SwiftUI

struct OfflineInlineStatusView: View {
    @ObservedObject var store: OfflineTranslationStore

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: store.status.installed ? "checkmark.circle.fill" : "exclamationmark.circle")
                .foregroundColor(store.status.installed ? .green : .secondary)
            Text(store.status.installed ? String(localized: "offline.installed") : String(localized: "offline.notInstalled"))
                .font(.system(size: UIConstants.Font.small))
                .foregroundColor(.secondary)
            Spacer()
            if store.status.state == .downloading {
                ProgressView(value: Double(store.status.step), total: Double(max(store.status.totalSteps, 1)))
                    .progressViewStyle(.linear)
                    .frame(width: 80)
                Text("\(store.status.step)/\(store.status.totalSteps)")
                    .font(.system(size: UIConstants.Font.caption))
                    .foregroundColor(.secondary)
            } else {
                Text(store.status.state == .ready ? String(localized: "offline.badge.ready") : String(localized: "offline.badge.idle"))
                    .font(.system(size: UIConstants.Font.caption, weight: .medium))
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(Color.primary.opacity(0.08))
                    .cornerRadius(4)
            }
            Button(String(localized: "offline.manage")) {
                // Open Offline tab — post notification to switch tab? For now open Settings and hint
                NSApp.sendAction(Selector(("showSettings:")), to: nil, from: nil)
            }
            .buttonStyle(.link)
            .font(.system(size: UIConstants.Font.small))
        }
        .padding(8)
        .background(Color.primary.opacity(UIConstants.Opacity.card))
        .cornerRadius(UIConstants.Layout.smallRadius)
    }
}
