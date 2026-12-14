import SwiftUI

struct ClipboardPanelHeader: View {
    @Binding var searchText: String
    @Binding var activeFilter: ClipboardPanelFilter?
    let activeScreenTool: ClipboardScreenTool?
    let selectedCount: Int
    var searchFocus: FocusState<Bool>.Binding
    let runScreenTool: (ClipboardScreenTool) -> Void
    let pasteSelection: () -> Void

    var body: some View {
        VStack(spacing: 7) {
            HStack(spacing: 7) {
                Text(L10n.string("menu.clipz"))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.secondary)

                ForEach(ClipboardScreenTool.allCases) { tool in
                    screenToolButton(tool)
                }

                HStack(spacing: 5) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 13, weight: .regular))
                        .foregroundColor(.secondary)

                    TextField(L10n.string("clipz.search.placeholder"), text: $searchText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13))
                        .focused(searchFocus)
                }
                .padding(.horizontal, 6)
                .frame(height: 24)
                .background(Color.primary.opacity(0.055))
                .cornerRadius(6)
            }

            ClipboardPanelFilterBar(
                selection: $activeFilter,
                selectedCount: selectedCount,
                pasteSelection: pasteSelection
            )
        }
        .padding(.horizontal, 14)
        .padding(.top, 14)
        .padding(.bottom, 5)
    }

    private func screenToolButton(_ tool: ClipboardScreenTool) -> some View {
        Button { runScreenTool(tool) } label: {
            ZStack {
                Image(systemName: tool.systemImage)
                    .font(.system(size: 13, weight: .semibold))
                    .opacity(activeScreenTool == tool ? 0.25 : 1)
                if activeScreenTool == tool {
                    ProgressView()
                        .scaleEffect(0.42)
                }
            }
            .frame(width: 24, height: 24)
        }
        .buttonStyle(.plain)
        .disabled(activeScreenTool != nil)
        .help(tool.help)
        .accessibilityLabel(tool.help)
    }
}
