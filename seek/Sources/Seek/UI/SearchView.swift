import AppKit
import AppzUI
import SwiftUI

struct SearchView: View {
    @ObservedObject var viewModel: SearchViewModel

    private let placeholder = "Tìm ứng dụng hoặc gõ / để tìm thư mục"
    /// Resolved once per view construction instead of on every row render.
    private let home = NSHomeDirectory()

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            if hasResults {
                resultsList
            } else {
                emptyState
            }
            statusRow
            footer
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(MacVisualEffectView(material: .hudWindow))
        .clipShape(RoundedRectangle(cornerRadius: PanelGeometry.cornerRadius, style: .continuous))
    }

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 20))
                .foregroundStyle(.secondary)
            ZStack(alignment: .leading) {
                if viewModel.query.isEmpty {
                    Text(placeholder)
                        .font(.system(size: 22))
                        .foregroundStyle(.secondary)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
                SearchTextField(
                    text: $viewModel.query,
                    placeholder: placeholder,
                    fontSize: 22
                )
                .frame(height: 30)
            }
            if !viewModel.query.isEmpty {
                Button {
                    viewModel.query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(.secondary)
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Xoá tìm kiếm")
                .accessibilityLabel("Xoá tìm kiếm")
            }
        }
        .padding(.horizontal, PanelGeometry.contentHorizontalPadding)
        .frame(height: PanelGeometry.headerHeight)
    }

    private var resultsList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 0) {
                    if viewModel.isFolderMode {
                        ForEach(viewModel.folderResults.indices, id: \.self) { index in
                            folderRow(at: index)
                        }
                    } else {
                        ForEach(viewModel.results.indices, id: \.self) { index in
                            appRow(at: index)
                        }
                    }
                }
                .padding(PanelGeometry.listPadding)
            }
            .scrollIndicators(.visible)
            // Rows are identified by the result's own id (ForEach). Keying them by
            // index made SwiftUI keep the old row when the match count did not change.
            .onChange(of: viewModel.selectedIndex) { _, newIndex in
                // A hover-driven selection must not scroll the list under the cursor.
                if viewModel.hoveredIndex == newIndex {
                    return
                }
                if let id = rowID(at: newIndex) {
                    proxy.scrollTo(id)
                }
            }
            .onChange(of: viewModel.query) { _, _ in
                if let id = rowID(at: 0) {
                    proxy.scrollTo(id)
                }
            }
        }
    }

    private func folderRow(at index: Int) -> some View {
        let folder = viewModel.folderResults[index]
        return FolderRow(
            folder: folder,
            icon: viewModel.icon(forPath: folder.url.path),
            isSelected: index == viewModel.selectedIndex,
            isCopied: viewModel.copiedFolderID == folder.id,
            onCopy: {
                viewModel.selectedIndex = index
                viewModel.copySelectedPath(quoted: viewModel.copiedQuoted)
            },
            home: home
        )
        .contentShape(Rectangle())
        .onTapGesture {
            viewModel.selectedIndex = index
            viewModel.launchSelected()
        }
        .onHover {
            if $0 {
                viewModel.hoverSelect(index)
            }
        }
    }

    private func appRow(at index: Int) -> some View {
        let entry = viewModel.results[index]
        return SearchRow(
            entry: entry,
            icon: viewModel.icon(for: entry),
            isSelected: index == viewModel.selectedIndex,
            isRunning: viewModel.isRunning(entry),
            home: home
        )
        .contentShape(Rectangle())
        .onTapGesture { viewModel.launch(entry) }
        .onHover {
            if $0 {
                viewModel.hoverSelect(index)
            }
        }
    }

    private var emptyState: some View {
        HStack(spacing: 8) {
            if isScanning {
                ProgressView()
                    .controlSize(.small)
            }
            Text(isScanning ? scanningText : "Không tìm thấy kết quả")
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.vertical, 12)
    }

    @ViewBuilder private var statusRow: some View {
        if let statusText = viewModel.statusText {
            HStack(spacing: 6) {
                if isScanning {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Image(systemName: "exclamationmark.triangle.fill")
                }
                Text(statusText)
                    .font(.system(size: 11))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 0)
            }
            .foregroundStyle(statusColor)
            .padding(.horizontal, PanelGeometry.contentHorizontalPadding)
            .frame(height: PanelGeometry.statusRowHeight)
            .accessibilityElement(children: .combine)
        }
    }

    private var footer: some View {
        Text(SearchKeyCommand.footerHints(isFolderMode: viewModel.isFolderMode))
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.horizontal, PanelGeometry.contentHorizontalPadding)
            .frame(height: PanelGeometry.footerHeight)
    }

    private func rowID(at index: Int) -> String? {
        if viewModel.isFolderMode {
            return viewModel.folderResults.indices.contains(index) ? viewModel.folderResults[index].id : nil
        }
        return viewModel.results.indices.contains(index) ? viewModel.results[index].id : nil
    }

    private var hasResults: Bool {
        viewModel.isFolderMode ? !viewModel.folderResults.isEmpty : !viewModel.results.isEmpty
    }

    private var isScanning: Bool {
        viewModel.isFolderMode ? viewModel.isFolderScanning : viewModel.isAppScanning
    }

    private var scanningText: String {
        viewModel.isFolderMode ? "Đang quét thư mục…" : "Đang tải ứng dụng…"
    }

    /// Status text itself lives on the view model (`statusText`), so the panel controller's
    /// height derivation reads the exact same source instead of mirroring this view.
    private var statusColor: Color {
        if viewModel.launchError != nil {
            return .red
        }
        return isScanning ? .secondary : .orange
    }
}

private enum RowAppearance {
    static let selectedForeground = Color(nsColor: .alternateSelectedControlTextColor)
    static let selectedSecondary = selectedForeground.opacity(0.8)
    static let selectedBackground = Color(nsColor: .selectedContentBackgroundColor)
}

private struct SearchRow: View {
    let entry: AppEntry
    let icon: NSImage
    let isSelected: Bool
    let isRunning: Bool
    /// Home directory, resolved once per row construction rather than on every render.
    var home: String = NSHomeDirectory()

    var body: some View {
        HStack(spacing: 12) {
            Image(nsImage: icon)
                .resizable()
                .frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.name)
                    .font(.system(size: 15, weight: .medium))
                    .lineLimit(1)
                Text(parentPath)
                    .font(.system(size: 11))
                    .foregroundStyle(isSelected ? RowAppearance.selectedSecondary : Color.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 0)
            if isRunning {
                Circle()
                    .fill(Color.green)
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.9), lineWidth: 1.5))
                    .frame(width: 8, height: 8)
                    .accessibilityLabel("Đang chạy")
            }
        }
        .padding(.horizontal, PanelGeometry.rowHorizontalPadding)
        .frame(height: PanelGeometry.rowHeight)
        .foregroundStyle(isSelected ? RowAppearance.selectedForeground : Color.primary)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(isSelected ? RowAppearance.selectedBackground : Color.clear)
        )
    }

    private var parentPath: String {
        let path = entry.url.deletingLastPathComponent().path
        return AbbreviatedPath.abbreviatedPath(path, home: home)
    }
}

private struct FolderRow: View {
    let folder: FolderEntry
    let icon: NSImage
    let isSelected: Bool
    let isCopied: Bool
    let onCopy: () -> Void
    /// Home directory, resolved once per row construction rather than on every render.
    var home: String = NSHomeDirectory()
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 12) {
            Image(nsImage: icon)
                .resizable()
                .frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(folder.name)
                    .font(.system(size: 15, weight: .medium))
                    .lineLimit(1)
                Text(displayPath)
                    .font(.system(size: 11))
                    .foregroundStyle(isSelected ? RowAppearance.selectedSecondary : Color.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 0)
            copyAffordance
        }
        .padding(.horizontal, PanelGeometry.rowHorizontalPadding)
        .frame(height: PanelGeometry.rowHeight)
        .foregroundStyle(isSelected ? RowAppearance.selectedForeground : Color.primary)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(isSelected ? RowAppearance.selectedBackground : Color.clear)
        )
        .onHover { isHovered = $0 }
    }

    /// The trailing slot is always reserved, so showing the copy button never shifts the row.
    private var copyAffordance: some View {
        ZStack(alignment: .trailing) {
            if isSelected || isHovered {
                Button(action: onCopy) {
                    Group {
                        if isCopied {
                            Text("Đã chép")
                                .font(.system(size: 11, weight: .medium))
                        } else {
                            Image(systemName: "doc.on.doc")
                                .font(.system(size: 12))
                        }
                    }
                    .frame(minWidth: PanelGeometry.copyButtonSize, minHeight: PanelGeometry.copyButtonSize)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(isCopied ? "Đã chép đường dẫn" : "Chép đường dẫn")
                .accessibilityLabel(isCopied ? "Đã chép đường dẫn" : "Chép đường dẫn")
                .accessibilityHint("Sao chép đường dẫn của tệp/thư mục")
                .foregroundStyle(isSelected ? RowAppearance.selectedForeground : Color.secondary)
            }
        }
        .frame(
            width: PanelGeometry.copyButtonReserve,
            height: PanelGeometry.copyButtonSize,
            alignment: .trailing
        )
    }

    private var displayPath: String {
        AbbreviatedPath.abbreviatedPath(folder.url.path, home: home)
    }
}
