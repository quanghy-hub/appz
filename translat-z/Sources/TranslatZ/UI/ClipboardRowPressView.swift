import AppKit
import SwiftUI

struct ClipboardRowPressView: NSViewRepresentable {
    let canPreview: Bool
    let tapAction: () -> Void
    let longPressAction: () -> Void

    func makeNSView(context _: Context) -> ClipboardRowPressNSView {
        let view = ClipboardRowPressNSView()
        view.canPreview = canPreview
        view.tapAction = tapAction
        view.longPressAction = longPressAction
        return view
    }

    func updateNSView(_ nsView: ClipboardRowPressNSView, context _: Context) {
        nsView.canPreview = canPreview
        nsView.tapAction = tapAction
        nsView.longPressAction = longPressAction
    }
}

final class ClipboardRowPressNSView: NSView {
    var canPreview = false
    var tapAction: (() -> Void)?
    var longPressAction: (() -> Void)?

    private var didLongPress = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = false
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
    }

    override func mouseDown(with _: NSEvent) {
        didLongPress = false

        guard canPreview else { return }
        perform(#selector(fireLongPress), with: nil, afterDelay: 0.45)
    }

    override func mouseUp(with _: NSEvent) {
        NSObject.cancelPreviousPerformRequests(
            withTarget: self,
            selector: #selector(fireLongPress),
            object: nil
        )

        if didLongPress {
            didLongPress = false
        } else {
            tapAction?()
        }
    }

    override func mouseDragged(with event: NSEvent) {
        if abs(event.deltaX) > 3 || abs(event.deltaY) > 3 {
            NSObject.cancelPreviousPerformRequests(
                withTarget: self,
                selector: #selector(fireLongPress),
                object: nil
            )
        }
    }

    @objc private func fireLongPress() {
        didLongPress = true
        longPressAction?()
    }
}
