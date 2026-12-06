import AppKit

public enum ClipboardContent: @unchecked Sendable {
    case text(String)
    case image(NSImage, Data?)
    case fileURL(URL, isDirectory: Bool)
}

/// Abstraction over the app's clipboard writer so the shared history store can copy an item back to the
/// pasteboard without depending on the app-specific `ClipboardManager`.
@MainActor
public protocol ClipboardContentWriting {
    func writeToClipboard(_ content: ClipboardContent)
}
