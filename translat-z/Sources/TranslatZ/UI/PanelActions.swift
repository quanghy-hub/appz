import AppzClipboard
import Foundation

@MainActor
public protocol PanelActions: AnyObject {
    var clipboardManager: ClipboardManager { get }
    var clipboardHistoryStore: ClipboardHistoryStore! { get }
}
