import SwiftUI

enum ClipboardPanelFilter: String, CaseIterable {
    case text = "Text"
    case url = "URL"
    case code = "Code"
    case hex = "Hex"
    case images = "Images"
    case file = "File"
    case folder = "Folder"

    /// Localized button title; `rawValue` stays a stable, non-localized identifier.
    var title: String {
        switch self {
        case .text: L10n.string("clipz.filter.text")
        case .url: L10n.string("clipz.filter.url")
        case .code: L10n.string("clipz.filter.code")
        case .hex: L10n.string("clipz.filter.hex")
        case .images: L10n.string("clipz.filter.images")
        case .file: L10n.string("clipz.filter.file")
        case .folder: L10n.string("clipz.filter.folder")
        }
    }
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
            Text(filter.title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(isSelected ? .white : .secondary)
                .padding(.horizontal, 9)
                .frame(height: UIConstants.Layout.minimumHitTarget)
                .background(isSelected ? Color.accentColor : Color.primary.opacity(0.055))
                .cornerRadius(7)
        }
        .buttonStyle(.plain)
        .help(L10n.format("clipz.filter.help %@", filter.title))
        .accessibilityLabel(filter.title)
        .accessibilityAddTraits(isSelected ? AccessibilityTraits.isSelected : AccessibilityTraits())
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
            .frame(height: UIConstants.Layout.minimumHitTarget)
            .background(selectedCount > 0 ? Color.accentColor : Color.primary.opacity(0.055))
            .cornerRadius(7)
        }
        .buttonStyle(.plain)
        .disabled(selectedCount == 0)
        .help(selectedCount == 0 ? L10n.string("clipz.filter.selectRows") : L10n.string("clipz.filter.pasteSelected"))
        .accessibilityLabel(L10n.string("clipz.filter.pasteSelected"))
        .accessibilityValue("\(selectedCount)")
    }
}
