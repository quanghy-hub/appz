import AppKit

/// Tạo và cấu hình `NSStatusItem` theo cùng một chuẩn cho mọi app.
@MainActor
public final class AppzStatusItem {
    public let item: NSStatusItem

    public init(length: CGFloat = NSStatusItem.squareLength) {
        item = NSStatusBar.system.statusItem(withLength: length)
        item.button?.imagePosition = .imageOnly
    }

    isolated deinit {
        // Gỡ khỏi menu bar khi bị giải phóng (gán lại/nil) để không còn ghost item.
        NSStatusBar.system.removeStatusItem(item)
    }

    public var button: NSStatusBarButton? {
        item.button
    }

    /// Gán SF Symbol (có fallback cho macOS cũ), mặc định là template để theo màu menu bar.
    public func setSymbol(
        _ name: String,
        accessibilityDescription: String? = nil,
        fallback: String? = nil,
        template: Bool = true
    ) {
        var image = NSImage(systemSymbolName: name, accessibilityDescription: accessibilityDescription)
        if image == nil, let fallback {
            image = NSImage(systemSymbolName: fallback, accessibilityDescription: accessibilityDescription)
        }
        image?.isTemplate = template
        button?.image = image
    }

    public func setImage(_ image: NSImage?) {
        button?.image = image
    }

    public func setMenu(_ menu: NSMenu?) {
        item.menu = menu
    }

    public func setToolTip(_ text: String?) {
        button?.toolTip = text
    }

    public func setAppearsDisabled(_ disabled: Bool) {
        button?.appearsDisabled = disabled
    }
}
