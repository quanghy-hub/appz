import AppKit
import AppzUI
import SwiftUI

struct SearchView: View {
    @ObservedObject var viewModel: SearchViewModel
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 20))
                    .foregroundStyle(.secondary)
                TextField("Tìm ứng dụng", text: $viewModel.query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 22))
                    .focused($isFocused)
            }
            .padding(.horizontal, 16)
            .frame(height: 56)

            if viewModel.isFolderMode {
                folderBody
            } else {
                appBody
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(MacVisualEffectView(material: .hudWindow))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .onAppear { isFocused = true }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { note in
            if note.object is SearchPanel {
                isFocused = true
            }
        }
    }

    // MARK: - App mode

    @ViewBuilder
    private var appBody: some View {
        if !viewModel.results.isEmpty {
            Divider()
            VStack(spacing: 0) {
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
                            viewModel.selectedIndex = index
                        }
                    }
                }
            }
            .padding(6)
            Text("⏎ mở · ⌘⏎ hiện trong Finder")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.horizontal, 16)
                .frame(height: 28)
        }
    }

    // MARK: - Folder mode

    @ViewBuilder
    private var folderBody: some View {
        let hint = folderHint(
            query: viewModel.query,
            isIndexing: viewModel.isFolderIndexing,
            hasResults: !viewModel.folderResults.isEmpty
        )
        if let hint {
            Divider()
            hintRow(for: hint)
            folderFooter
        } else if !viewModel.folderResults.isEmpty {
            Divider()
            VStack(spacing: 0) {
                ForEach(Array(viewModel.folderResults.enumerated()), id: \.element.id) { index, entry in
                    FolderRow(
                        entry: entry,
                        isSelected: index == viewModel.selectedIndex,
                        isCopied: isCopiedEntry(entry, copiedPath: viewModel.copiedPath),
                        home: viewModel.home
                    )
                    .contentShape(Rectangle())
                    .onTapGesture {
                        viewModel.selectedIndex = index
                        viewModel.openSelectedFolder()
                    }
                    .onHover {
                        if $0 {
                            viewModel.selectedIndex = index
                        }
                    }
                    .overlay(alignment: .trailing) {
                        CopyButton(
                            isCopied: isCopiedEntry(entry, copiedPath: viewModel.copiedPath),
                            isSelected: index == viewModel.selectedIndex
                        ) {
                            viewModel.selectedIndex = index
                            viewModel.copySelectedPath(quoted: false)
                        }
                        .padding(.trailing, 10)
                    }
                }
            }
            .padding(6)
            folderFooter
        }
    }

    private var folderFooter: some View {
        Text("↩ mở · ⌘↩ hiện trong Finder · ⌘C chép đường dẫn · ⌘⇧C chép có nháy")
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.horizontal, 16)
            .frame(height: 28)
    }

    private func hintText(for hint: FolderHint) -> String {
        switch hint {
        case .typeAfterSlash: "Gõ tên thư mục sau dấu /"
        case .indexing: "Đang lập chỉ mục thư mục…"
        case .noMatch: "Không có thư mục nào khớp"
        }
    }

    private func hintRow(for hint: FolderHint) -> some View {
        Text(hintText(for: hint))
            .font(.system(size: 15))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .frame(height: 44)
    }
}

// MARK: - FolderRow

private struct FolderRow: View {
    let entry: FolderEntry
    let isSelected: Bool
    let isCopied: Bool
    var home: String = NSHomeDirectory()

    private static let folderIcon: NSImage = {
        let img = NSWorkspace.shared.icon(for: .folder)
        img.size = NSSize(width: 28, height: 28)
        return img
    }()

    var body: some View {
        HStack(spacing: 12) {
            Image(nsImage: Self.folderIcon)
                .resizable()
                .frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.name)
                    .font(.system(size: 15, weight: .medium))
                    .lineLimit(1)
                Text(entry.displayPath(home: home))
                    .font(.system(size: 11))
                    .foregroundStyle(isSelected ? Color.white.opacity(0.8) : Color.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 0)
            if isRunningDotPlaceholder {
                EmptyView()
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

    /// Unused — keeps the layout identical to SearchRow (trailing edge reserved for copy button overlay)
    private var isRunningDotPlaceholder: Bool {
        false
    }
}

// MARK: - CopyButton

private struct CopyButton: View {
    let isCopied: Bool
    let isSelected: Bool
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Group {
            if isCopied {
                HStack(spacing: 4) {
                    Image(systemName: "checkmark")
                        .foregroundStyle(Color.green)
                    Text("Đã chép")
                        .font(.system(size: 11))
                        .foregroundStyle(Color.green)
                }
            } else {
                Button(action: action) {
                    Image(systemName: "doc.on.doc")
                        .font(.system(size: 13))
                        .foregroundStyle(isSelected ? Color.white.opacity(0.8) : Color.secondary)
                }
                .buttonStyle(.plain)
                .help("Chép đường dẫn (⌘C)")
            }
        }
        .opacity(isCopied || isHovered || isSelected ? 1 : 0)
        .onHover { isHovered = $0 }
    }
}

// MARK: - SearchRow (app mode)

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
