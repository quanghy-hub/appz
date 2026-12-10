import AppKit
import AppzClipboard
import AppzUI
import SwiftUI

@MainActor
final class ClipboardPreviewPresenter {
    static let shared = ClipboardPreviewPresenter()

    private(set) var panel: ClipboardPreviewPanel?

    var isShowing: Bool {
        panel?.isVisible == true
    }

    private init() {}

    func show(text: String, owner: NSWindow, onClose: @escaping () -> Void) {
        let panel = panel ?? ClipboardPreviewPanel()
        self.panel = panel
        panel.show(
            content: .text(text),
            owner: owner,
            near: NSEvent.mouseLocation,
            onClose: onClose
        )
    }

    func show(image: NSImage, title: String, owner: NSWindow, onClose: @escaping () -> Void) {
        let panel = panel ?? ClipboardPreviewPanel()
        self.panel = panel
        panel.show(
            content: .image(image, title),
            owner: owner,
            near: NSEvent.mouseLocation,
            onClose: onClose
        )
    }
}

enum ClipboardPreviewContent {
    case text(String)
    case image(NSImage, String)
}

final class ClipboardPreviewPanel: AppzPopupPanel {
    private let hostingView: NSHostingView<ClipboardPreviewPanelView>
    private let outsideClickDismissalMonitor = PanelOutsideClickDismissalMonitor()
    private(set) weak var ownerWindow: NSWindow?
    private var closeAction: (() -> Void)?

    init() {
        hostingView = NSHostingView(rootView: ClipboardPreviewPanelView(content: .text(""), closeAction: {}))

        super.init(
            contentRect: NSRect(
                x: 0,
                y: 0,
                width: UIConstants.Panel.previewWidth,
                height: UIConstants.Panel.previewHeight
            ),
            resizable: true,
            movableByWindowBackground: true
        )
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        minSize = NSSize(width: 360, height: 220)
        contentView = hostingView
        hostingView.rootView = ClipboardPreviewPanelView(content: .text(""), closeAction: { [weak self] in
            self?.orderOut(nil)
        })
    }

    override var canBecomeMain: Bool {
        true
    }

    fileprivate func show(content: ClipboardPreviewContent, owner: NSWindow, near screenPoint: NSPoint, onClose: @escaping () -> Void) {
        if ownerWindow !== owner {
            ownerWindow?.removeChildWindow(self)
            owner.addChildWindow(self, ordered: .above)
            ownerWindow = owner
        }
        let previousCloseAction = closeAction
        closeAction = nil
        previousCloseAction?()
        closeAction = onClose
        hostingView.rootView = ClipboardPreviewPanelView(content: content, closeAction: { [weak self] in
            self?.closePreview()
        })
        setFrame(previewFrame(near: screenPoint, ownerFrame: owner.frame), display: true)
        orderFrontRegardless()
        outsideClickDismissalMonitor.start(for: self) { [weak self] in
            self?.closePreview()
        }
    }

    override func orderOut(_ sender: Any?) {
        outsideClickDismissalMonitor.stop()
        ownerWindow?.removeChildWindow(self)
        ownerWindow = nil
        closeAction?()
        closeAction = nil
        hostingView.rootView = ClipboardPreviewPanelView(content: .text(""), closeAction: { [weak self] in
            self?.orderOut(nil)
        })
        super.orderOut(sender)
    }

    func closePreview() {
        orderOut(nil)
    }

    private func previewFrame(near point: NSPoint, ownerFrame: NSRect) -> NSRect {
        PanelFrameClamping.clampedFrame(size: frame.size, near: point, ownerFrame: ownerFrame)
    }
}

struct ClipboardPreviewPanelView: View {
    let content: ClipboardPreviewContent
    let closeAction: () -> Void

    @MacroFreeState private var previewText: String
    @MacroFreeState private var isCopied = false
    @MacroFreeState private var copiedResetTask: Task<Void, Never>?

    init(content: ClipboardPreviewContent, closeAction: @escaping () -> Void) {
        self.content = content
        self.closeAction = closeAction
        if case let .text(text) = content {
            _previewText = MacroFreeState(wrappedValue: text)
        } else {
            _previewText = MacroFreeState(wrappedValue: "")
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Spacer()

                Button(action: copyContent) {
                    HStack(spacing: 4) {
                        Image(systemName: isCopied ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 13, weight: .semibold))
                        if isCopied {
                            Text(L10n.string("panel.target.copied"))
                                .font(.system(size: 11, weight: .semibold))
                        }
                    }
                    .frame(minWidth: UIConstants.Layout.minimumHitTarget, minHeight: UIConstants.Layout.minimumHitTarget)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundColor(isCopied ? .green : .primary)
                .help(L10n.string("clipz.preview.copy"))
                .accessibilityLabel(isCopied ? L10n.string("panel.target.copied") : L10n.string("clipz.preview.copy"))

                Button(action: closeAction) {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .semibold))
                        .frame(width: UIConstants.Layout.minimumHitTarget, height: UIConstants.Layout.minimumHitTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(L10n.string("clipz.footer.close"))
                .accessibilityLabel(L10n.string("clipz.footer.close"))
            }
            .padding(.top, 8)
            .padding(.bottom, 4)
            .padding(.trailing, 10)
            .padding(.leading, 10)

            switch content {
            case .text:
                BorderlessPreviewTextView(text: $previewText)
                    .padding(.horizontal, 8)
                    .padding(.bottom, 8)
            case let .image(image, title):
                VStack(spacing: 8) {
                    Text(title)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    GeometryReader { proxy in
                        Image(nsImage: image)
                            .resizable()
                            .scaledToFit()
                            .frame(width: proxy.size.width, height: proxy.size.height)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 10)
            }
        }
        .background(MacVisualEffectView().cornerRadius(UIConstants.Layout.cornerRadius))
        .clipShape(RoundedRectangle(cornerRadius: UIConstants.Layout.cornerRadius))
        .onDisappear {
            copiedResetTask?.cancel()
        }
    }

    func copyContent() {
        let pasteboard = NSPasteboard.appGeneral
        pasteboard.clearContents()

        let success: Bool = switch content {
        case .text:
            pasteboard.setString(previewText, forType: .string)
        case let .image(image, _):
            pasteboard.writeObjects([image])
        }
        if success {
            isCopied = true
            copiedResetTask?.cancel()
            copiedResetTask = Task {
                try? await Task.sleep(nanoseconds: UInt64(UIConstants.Timing.copiedReset * 1_000_000_000))
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    isCopied = false
                }
            }
        } else {
            NSSound.beep()
        }
    }
}

struct BorderlessPreviewTextView: NSViewRepresentable {
    @Binding var text: String

    func makeNSView(context: Context) -> NSScrollView {
        let textView = NSTextView()
        textView.isEditable = false
        textView.isSelectable = true
        textView.isRichText = false
        textView.importsGraphics = false
        textView.drawsBackground = false
        textView.textColor = .labelColor
        textView.font = .systemFont(ofSize: 14)
        textView.textContainerInset = NSSize(width: 2, height: 2)
        textView.textContainer?.lineFragmentPadding = 0
        textView.autoresizingMask = [.width]
        textView.delegate = context.coordinator
        textView.string = text

        let scrollView = NSScrollView()
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay
        scrollView.documentView = textView
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context _: Context) {
        guard let textView = scrollView.documentView as? NSTextView else { return }
        if textView.string != text {
            textView.string = text
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text)
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        @Binding private var text: String

        init(text: Binding<String>) {
            _text = text
        }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            text = textView.string
        }
    }
}
