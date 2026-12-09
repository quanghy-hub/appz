import AppKit
import AppzClipboard
import SwiftUI

/// Icon, help text and action for a row's secondary button, kept together so they cannot drift apart.
private struct SecondaryRowAction {
    let icon: String
    let help: String
    let perform: () -> Void
}

struct ClipboardHistoryRow: View {
    let item: ClipboardHistoryItem
    let image: NSImage?
    let fontSize: Double
    let selectionNumber: Int?
    var isFocused: Bool = false
    let toggleSelectionAction: () -> Void
    let pasteAction: () -> Void
    let searchAction: () -> Void
    let moveAction: () -> Void
    let translateAction: () -> Void
    let pinAction: () -> Void
    let deleteAction: () -> Void
    let ocrAction: () -> Void
    let isOCRRunning: Bool
    let previewAction: () -> Void
    var asyncImageLoader: (@MainActor () async -> NSImage?)?

    @MacroFreeState private var loadedImage: NSImage?

    @MacroFreeState private var isHoveringContent = false
    @MacroFreeState private var isHoveringSearch = false
    @MacroFreeState private var isHoveringMove = false
    @MacroFreeState private var isHoveringPreview = false
    @MacroFreeState private var isHoveringSelection = false
    @MacroFreeState private var isHoveringPin = false
    @MacroFreeState private var isHoveringTranslate = false
    @MacroFreeState private var isHoveringDelete = false
    @MacroFreeState private var isHoveringOCR = false

    private var isLongText: Bool {
        ClipboardHistoryRowFormatter.isLongText(for: item)
    }

    private var displayText: String {
        ClipboardHistoryRowFormatter.displayText(for: item)
    }

    private var rowHeight: CGFloat {
        item.kind == .image ? max(36, fontSize + 18) : max(26, fontSize + 8)
    }

    private var isSelected: Bool {
        selectionNumber != nil
    }

    var body: some View {
        HStack(spacing: 2) {
            selectionSlot

            HStack(spacing: 5) {
                thumbnail

                Text(displayText)
                    .font(.system(size: fontSize))
                    .foregroundColor(.primary.opacity(0.88))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity)
            .frame(height: rowHeight)
            .background(isHoveringContent ? Color.primary.opacity(0.08) : Color.primary.opacity(0.045))
            .cornerRadius(8)
            .contentShape(Rectangle())
            .overlay {
                ClipboardRowPressView(
                    canPreview: item.kind == .text && isLongText,
                    accessibilityLabel: item.preview,
                    tapAction: pasteAction,
                    longPressAction: preview
                )
                .clipped()
            }
            .overlay {
                if isFocused {
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(Color.accentColor.opacity(0.9), lineWidth: 1.5)
                        .allowsHitTesting(false)
                }
            }
            .layoutPriority(0)
            .onHover { hovering in
                isHoveringContent = hovering
            }

            if item.kind != .image {
                actionSlot(isHovering: isHoveringSearch) {
                    searchButton
                }
                .onHover { isHoveringSearch = $0 }
            }

            if item.kind == .file || item.kind == .folder {
                actionSlot(isHovering: isHoveringMove) {
                    moveButton
                }
                .onHover { isHoveringMove = $0 }
            }

            if item.kind == .image {
                actionSlot(isHovering: isHoveringPreview, height: max(36, fontSize + 18)) {
                    imagePreviewButton
                }
                .onHover { isHoveringPreview = $0 }
            }

            if item.kind == .image {
                actionSlot(isHovering: isHoveringOCR, height: max(36, fontSize + 18)) {
                    ocrButton
                }
                .onHover { isHoveringOCR = $0 }
            }

            if item.kind == .text {
                actionSlot(isHovering: isHoveringTranslate) {
                    translateButton
                }
                .onHover { isHoveringTranslate = $0 }
            }

            actionSlot(isHovering: isHoveringPin) {
                pinButton
            }
            .onHover { isHoveringPin = $0 }

            actionSlot(isHovering: isHoveringDelete) {
                deleteButton
            }
            .onHover { isHoveringDelete = $0 }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 0)
        .task(id: item.id) {
            // Decode the thumbnail off the render path; the store caches it after the first load.
            guard image == nil, item.kind == .image, let asyncImageLoader else { return }
            loadedImage = await asyncImageLoader()
        }
    }

    private var displayImage: NSImage? {
        image ?? loadedImage
    }

    private func preview() {
        guard item.kind == .text, isLongText else { return }
        previewAction()
    }

    private func actionSlot(
        isHovering: Bool,
        height: CGFloat? = nil,
        @ViewBuilder content: () -> some View
    ) -> some View {
        HStack {
            content()
        }
        .frame(width: 28, height: height ?? rowHeight)
        .background(isHovering ? Color.primary.opacity(0.08) : Color.primary.opacity(0.045))
        .cornerRadius(8)
        .layoutPriority(1)
    }

    @ViewBuilder
    private var thumbnail: some View {
        if let displayImage {
            Image(nsImage: displayImage)
                .resizable()
                .scaledToFill()
                .frame(width: 34, height: 26)
                .clipped()
                .cornerRadius(4)
        } else if item.kind == .image {
            Image(systemName: "photo")
                .font(.system(size: 12))
                .foregroundColor(.secondary)
                .frame(width: 34, height: 26)
                .background(Color.primary.opacity(0.08))
                .cornerRadius(4)
        } else if item.kind == .file || item.kind == .folder {
            Image(systemName: item.kind == .folder ? "folder" : "doc")
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(.secondary)
                .frame(width: 34, height: 26)
                .background(Color.primary.opacity(0.08))
                .cornerRadius(4)
        } else {
            Color.clear
                .frame(width: 0, height: 0)
        }
    }
}

// MARK: - Action buttons

extension ClipboardHistoryRow {
    private var pinButton: some View {
        Button(action: pinAction) {
            Image(systemName: item.isPinned ? "pin.fill" : "pin")
                .font(.system(size: max(12, fontSize - 1)))
                .foregroundColor(item.isPinned ? .accentColor : (isHoveringPin ? .primary.opacity(0.8) : .secondary.opacity(0.65)))
                .frame(width: 20, height: 20)
                .clipboardRowActionHitArea()
        }
        .buttonStyle(.plain)
        .help(item.isPinned ? L10n.string("clipz.row.unpin") : L10n.string("clipz.row.pin"))
        .accessibilityLabel(item.isPinned ? L10n.string("clipz.row.unpin") : L10n.string("clipz.row.pin"))
    }

    private var selectionSlot: some View {
        Button(action: toggleSelectionAction) {
            selectionIndicator
                .clipboardRowActionHitArea()
        }
        .buttonStyle(.plain)
        .frame(width: 28, height: rowHeight)
        .background(isHoveringSelection ? Color.primary.opacity(0.08) : Color.primary.opacity(0.045))
        .cornerRadius(8)
        .layoutPriority(1)
        .onHover { isHoveringSelection = $0 }
        .help(isSelected ? L10n.string("clipz.row.unselect") : L10n.string("clipz.row.select"))
        .accessibilityLabel(isSelected ? L10n.string("clipz.row.unselect") : L10n.string("clipz.row.select"))
    }

    @ViewBuilder
    private var selectionIndicator: some View {
        if let selectionNumber {
            Text("\(selectionNumber)")
                .font(.system(size: max(10, fontSize - 2), weight: .semibold))
                .foregroundColor(.white)
                .frame(width: 20, height: 20)
                .background(Color.accentColor)
                .cornerRadius(4)
        } else {
            Image(systemName: "square")
                .font(.system(size: max(13, fontSize)))
                .foregroundColor(isHoveringSelection ? .primary.opacity(0.8) : .secondary.opacity(0.65))
                .frame(width: 20, height: 20)
        }
    }

    private var searchButton: some View {
        let action = secondaryAction
        return Button(action: action.perform) {
            Image(systemName: action.icon)
                .font(.system(size: max(12, fontSize - 1)))
                .foregroundColor(isHoveringSearch ? .primary.opacity(0.8) : .secondary.opacity(0.65))
                .frame(width: 20, height: 20)
                .clipboardRowActionHitArea()
        }
        .buttonStyle(.plain)
        .help(action.help)
        .accessibilityLabel(action.help)
    }

    /// One mapping keeps the icon, help text and action for the secondary row button in sync.
    private var secondaryAction: SecondaryRowAction {
        if item.kind == .file || item.kind == .folder {
            return SecondaryRowAction(icon: "folder", help: L10n.string("clipz.row.revealInFinder"), perform: searchAction)
        }
        if item.kind == .text, SearchURLBuilder.webURL(for: item.text ?? "") != nil {
            return SecondaryRowAction(icon: "arrow.up.right", help: L10n.string("clipz.row.openLink"), perform: searchAction)
        }
        return SecondaryRowAction(icon: "magnifyingglass", help: L10n.string("clipz.row.search"), perform: searchAction)
    }

    private var moveButton: some View {
        Button(action: moveAction) {
            Image(systemName: "arrow.right")
                .font(.system(size: max(12, fontSize - 1), weight: .semibold))
                .foregroundColor(isHoveringMove ? .primary.opacity(0.8) : .secondary.opacity(0.65))
                .frame(width: 20, height: 20)
                .clipboardRowActionHitArea()
        }
        .buttonStyle(.plain)
        .help(item.kind == .folder ? L10n.string("clipz.row.moveFolder") : L10n.string("clipz.row.moveFile"))
        .accessibilityLabel(item.kind == .folder ? L10n.string("clipz.row.moveFolder") : L10n.string("clipz.row.moveFile"))
    }

    private var translateButton: some View {
        Button(action: translateAction) {
            Image(systemName: "character.book.closed")
                .font(.system(size: max(12, fontSize - 1)))
                .foregroundColor(isHoveringTranslate ? .primary.opacity(0.8) : .secondary.opacity(0.65))
                .frame(width: 20, height: 20)
                .clipboardRowActionHitArea()
        }
        .buttonStyle(.plain)
        .help(L10n.string("clipz.row.translate"))
        .accessibilityLabel(L10n.string("clipz.row.translate"))
    }

    private var imagePreviewButton: some View {
        Button(action: previewAction) {
            Image(systemName: "eye")
                .font(.system(size: max(12, fontSize - 1)))
                .foregroundColor(isHoveringPreview ? .primary.opacity(0.8) : .secondary.opacity(0.65))
                .frame(width: 20, height: 20)
                .clipboardRowActionHitArea()
        }
        .buttonStyle(.plain)
        .help(L10n.string("clipz.row.previewImage"))
        .accessibilityLabel(L10n.string("clipz.row.previewImage"))
    }

    private var ocrButton: some View {
        Button(action: ocrAction) {
            Group {
                if isOCRRunning {
                    ProgressView()
                        .scaleEffect(0.42)
                } else {
                    Image(systemName: "text.viewfinder")
                        .font(.system(size: max(12, fontSize - 1)))
                        .foregroundColor(isHoveringOCR ? .primary.opacity(0.8) : .secondary.opacity(0.65))
                }
            }
            .frame(width: 20, height: 20)
            .clipboardRowActionHitArea()
        }
        .buttonStyle(.plain)
        .disabled(isOCRRunning)
        .help(L10n.string("clipz.row.ocr"))
        .accessibilityLabel(L10n.string("clipz.row.ocr"))
    }

    private var deleteButton: some View {
        Button(action: deleteAction) {
            Image(systemName: "xmark")
                .font(.system(size: max(10, fontSize - 3)))
                .foregroundColor(isHoveringDelete ? .red.opacity(0.8) : .secondary.opacity(0.6))
                .frame(width: 20, height: 20)
                .clipboardRowActionHitArea()
        }
        .buttonStyle(.plain)
        .help(L10n.string("clipz.row.delete"))
        .accessibilityLabel(L10n.string("clipz.row.delete"))
    }
}
