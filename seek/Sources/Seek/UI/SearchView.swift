import AppKit
import AppzUI
import SwiftUI

struct SearchView: View {
    @ObservedObject var viewModel: SearchViewModel

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 20))
                    .foregroundStyle(.secondary)
                ZStack(alignment: .leading) {
                    if viewModel.query.isEmpty {
                        Text("Tìm ứng dụng hoặc gõ / để tìm thư mục")
                            .font(.system(size: 22))
                            .foregroundStyle(.secondary)
                            .allowsHitTesting(false)
                    }
                    SearchTextField(
                        text: $viewModel.query,
                        placeholder: "Tìm ứng dụng hoặc gõ / để tìm thư mục",
                        fontSize: 22
                    )
                    .frame(height: 30)
                }
            }
            .padding(.horizontal, 16)
            .frame(height: 56)

            if hasResults {
                Divider()
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            if viewModel.isFolderMode {
                                ForEach(Array(viewModel.folderResults.enumerated()), id: \.element.id) { index, folder in
                                    FolderRow(
                                        folder: folder,
                                        isSelected: index == viewModel.selectedIndex,
                                        isCopied: viewModel.copiedPath == folder.url.path,
                                        onCopy: {
                                            viewModel.selectedIndex = index
                                            viewModel.copySelectedPath(quoted: false)
                                        }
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
                            } else {
                                ForEach(Array(viewModel.results.enumerated()), id: \.element.id) { index, entry in
                                    SearchRow(
                                        entry: entry,
                                        icon: viewModel.icon(for: entry),
                                        isSelected: index == viewModel.selectedIndex,
                                        isRunning: viewModel.runningIDs.contains(entry.id)
                                    )
                                    .contentShape(Rectangle())
                                    .onTapGesture { viewModel.launch(entry) }
                                    .onHover {
                                        if $0 {
                                            viewModel.hoverSelect(index)
                                        }
                                    }
                                }
                            }
                        }
                        .padding(6)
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
                Text(footerText)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.horizontal, 16)
                    .frame(height: 28)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(MacVisualEffectView(material: .hudWindow))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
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

    private var footerText: String {
        if viewModel.isFolderMode, let status = viewModel.folderScanStatus {
            return "\(status) · ⏎ mở thư mục · ⌘C chép đường dẫn"
        }
        return viewModel.isFolderMode
            ? "⏎ mở thư mục · ⌘C chép đường dẫn · ⌘⇧C chép lệnh cd"
            : "⏎ mở · ⌘⏎ hiện trong Finder"
    }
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
                    .foregroundStyle(isSelected ? Color.white.opacity(0.8) : Color.secondary)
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
        .padding(.horizontal, 10)
        .frame(height: 44)
        .foregroundStyle(isSelected ? Color.white : Color.primary)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(isSelected ? Color.accentColor : Color.clear)
        )
    }

    private var parentPath: String {
        let path = entry.url.deletingLastPathComponent().path
        return abbreviatedParentPath(of: path, home: home)
    }
}

private struct FolderRow: View {
    let folder: FolderEntry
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
                    .foregroundStyle(isSelected ? Color.white.opacity(0.8) : Color.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 0)
            if isSelected || isHovered {
                Group {
                    if isCopied {
                        Text("Đã chép")
                            .font(.system(size: 11, weight: .medium))
                    } else {
                        Image(systemName: "doc.on.doc")
                            .font(.system(size: 12))
                            .accessibilityLabel("Chép đường dẫn")
                    }
                }
                .foregroundStyle(isSelected ? Color.white.opacity(0.9) : Color.secondary)
                .contentShape(Rectangle())
                .highPriorityGesture(TapGesture().onEnded { onCopy() })
                .accessibilityAddTraits(.isButton)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 44)
        .foregroundStyle(isSelected ? Color.white : Color.primary)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(isSelected ? Color.accentColor : Color.clear)
        )
        .onHover { isHovered = $0 }
    }

    private var icon: NSImage {
        FolderIconCache.icon(forPath: folder.url.path)
    }

    private var displayPath: String {
        abbreviatedParentPath(of: folder.url.path, home: home)
    }
}
