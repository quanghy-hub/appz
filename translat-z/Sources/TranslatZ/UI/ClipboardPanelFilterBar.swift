import SwiftUI

enum ClipboardPanelFilter: String, CaseIterable {
    case text = "Text"
    case images = "Images"
    case file = "File"
    case folder = "Folder"
}

struct ClipboardPanelFilterBar: View {
    @Binding var selection: ClipboardPanelFilter?
    let selectedCount: Int
    let pasteSelection: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            ForEach(ClipboardPanelFilter.allCases, id: \.self) { filter in
                filterButton(filter)
            }
            Spacer()
            pasteSelectionButton
        }
    }

    private func filterButton(_ filter: ClipboardPanelFilter) -> some View {
        let isSelected = selection == filter

        return Button {
            selection = isSelected ? nil : filter
        } label: {
            Text(filter.rawValue)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(isSelected ? .white : .secondary)
                .padding(.horizontal, 9)
                .frame(height: 22)
                .background(isSelected ? Color.accentColor : Color.primary.opacity(0.055))
                .cornerRadius(7)
        }
        .buttonStyle(.plain)
        .help("Filter \(filter.rawValue)")
    }

    private var pasteSelectionButton: some View {
        Button(action: pasteSelection) {
            HStack(spacing: 5) {
                Image(systemName: "doc.on.clipboard")
                    .font(.system(size: 12, weight: .semibold))
                if selectedCount > 0 {
                    Text("\(selectedCount)")
                        .font(.system(size: 11, weight: .semibold))
                }
            }
            .foregroundColor(selectedCount > 0 ? .white : .secondary)
            .padding(.horizontal, 9)
            .frame(height: 22)
            .background(selectedCount > 0 ? Color.accentColor : Color.primary.opacity(0.055))
            .cornerRadius(7)
        }
        .buttonStyle(.plain)
        .disabled(selectedCount == 0)
        .help(selectedCount == 0 ? "Select rows to paste" : "Paste selected rows")
    }
}
