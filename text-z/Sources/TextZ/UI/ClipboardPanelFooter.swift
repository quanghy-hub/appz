import AppzClipboard
import SwiftUI

struct ClipboardPanelFooter: View {
    @ObservedObject var store: ClipboardHistoryStore
    let closeAction: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Divider()
            HStack {
                Button { store.clearUnpinned() } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 12))
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundColor(.primary.opacity(0.78))
                .help(L10n.string("clipz.footer.clearUnpinned"))
                .accessibilityLabel(L10n.string("clipz.footer.clearUnpinned"))

                Button(action: store.undoClear) {
                    Image(systemName: "arrow.uturn.backward")
                        .font(.system(size: 12))
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundColor(store.canUndoClear ? .primary.opacity(0.78) : .secondary.opacity(0.35))
                .disabled(!store.canUndoClear)
                .help(L10n.string("clipz.footer.undoClear"))
                .accessibilityLabel(L10n.string("clipz.footer.undoClear"))

                Spacer()

                Button(action: closeAction) {
                    Image(systemName: "xmark")
                        .font(.system(size: 13))
                        .foregroundColor(.secondary)
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(L10n.string("clipz.footer.close"))
                .accessibilityLabel(L10n.string("clipz.footer.close"))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 5)
        }
    }
}
