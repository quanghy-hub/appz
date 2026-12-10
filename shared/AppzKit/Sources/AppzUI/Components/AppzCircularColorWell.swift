import AppKit
import SwiftUI

/// NSColorWell drawn as a small circle: the corner radius follows the current
/// height, so the swatch stays round at any size instead of turning into a capsule.
private final class RoundColorWell: NSColorWell {
    override var intrinsicContentSize: NSSize {
        NSSize(width: AppzRowMetrics.colorWellSize, height: AppzRowMetrics.colorWellSize)
    }

    override func layout() {
        super.layout()
        layer?.cornerRadius = bounds.height / 2
    }
}

/// Circular color well bound to a SwiftUI `Color`, for compact toggle rows.
public struct AppzCircularColorWell: NSViewRepresentable {
    @Binding public var color: Color
    public var isDisabled: Bool = false

    public init(color: Binding<Color>, isDisabled: Bool = false) {
        _color = color
        self.isDisabled = isDisabled
    }

    public func makeNSView(context: Context) -> NSColorWell {
        let colorWell = RoundColorWell()
        colorWell.colorWellStyle = .minimal
        colorWell.wantsLayer = true
        colorWell.layer?.masksToBounds = true
        colorWell.layer?.borderWidth = 1
        colorWell.layer?.borderColor = NSColor.separatorColor.cgColor
        colorWell.setContentHuggingPriority(.required, for: .horizontal)
        colorWell.setContentCompressionResistancePriority(.required, for: .horizontal)
        colorWell.color = NSColor(color)
        colorWell.target = context.coordinator
        colorWell.action = #selector(Coordinator.colorChanged(_:))
        return colorWell
    }

    public func updateNSView(_ nsView: NSColorWell, context _: Context) {
        nsView.color = NSColor(color)
        nsView.isEnabled = !isDisabled
        nsView.alphaValue = isDisabled ? 0.35 : 1.0
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    public final class Coordinator: NSObject {
        var parent: AppzCircularColorWell

        public init(_ parent: AppzCircularColorWell) {
            self.parent = parent
        }

        @MainActor @objc public func colorChanged(_ sender: NSColorWell) {
            parent.color = Color(nsColor: sender.color)
        }
    }
}
