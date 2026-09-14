import SwiftUI

struct ClipboardPanelFooter: View {
    @ObservedObject var store: ClipboardHistoryStore
    let closeAction: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Divider()
            HStack {
                Button(action: { store.clearUnpinned() }) {
                    Image(systemName: "trash")
                        .font(.system(size: 12))
                }
                .buttonStyle(.plain)
                .foregroundColor(.primary.opacity(0.78))
                .help("Clear all unpinned")

                Button(action: store.undoClear) {
                    Image(systemName: "arrow.uturn.backward")
                        .font(.system(size: 12))
                }
                .buttonStyle(.plain)
                .foregroundColor(store.canUndoClear ? .primary.opacity(0.78) : .secondary.opacity(0.35))
                .disabled(!store.canUndoClear)
                .help("Undo clear")

                Spacer()

                Button(action: closeAction) {
                    Image(systemName: "xmark")
                        .font(.system(size: 13))
                        .foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
                .help("Close")

                Image(systemName: "arrow.down.right.and.arrow.up.left")
                    .font(.system(size: 12))
                    .foregroundColor(.secondary.opacity(0.75))
                    .help("Drag the window edge to resize")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 5)
        }
    }
}
