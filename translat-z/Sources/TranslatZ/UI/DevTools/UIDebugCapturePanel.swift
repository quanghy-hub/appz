#if DEBUG
    import AppKit
    import AppzClipboard
    import SwiftUI

    final class UIDebugCapturePanel: NSPanel {
        init(
            contentRect: NSRect,
            store: ClipboardHistoryStore,
            clipboardManager: ClipboardManager,
            capturedImage: NSImage? = nil
        ) {
            super.init(
                contentRect: contentRect,
                styleMask: [.titled, .closable, .resizable],
                backing: .buffered,
                defer: false
            )

            title = "AI UI Debug Capture"
            level = .floating
            isMovableByWindowBackground = true
            isReleasedWhenClosed = false
            minSize = NSSize(width: 820, height: 520)

            contentView = NSHostingView(
                rootView: UIDebugCaptureView(
                    store: store,
                    clipboardManager: clipboardManager,
                    panel: self,
                    initialImage: capturedImage
                )
            )
        }
    }
#endif
