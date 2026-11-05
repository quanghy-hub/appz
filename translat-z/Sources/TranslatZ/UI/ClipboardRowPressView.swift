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
    var longPressDelay: TimeInterval = 0.45

    private(set) var gesture = RowPressGesture()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = false
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
    }

    override func mouseDown(with _: NSEvent) {
        let action = gesture.down(canPreview: canPreview)
        if action == .scheduleLongPress {
            perform(#selector(fireLongPress), with: nil, afterDelay: longPressDelay)
        }
    }

    override func mouseUp(with event: NSEvent) {
        NSObject.cancelPreviousPerformRequests(
            withTarget: self,
            selector: #selector(fireLongPress),
            object: nil
        )

        let pointInView = convert(event.locationInWindow, from: nil)
        let insideBounds = bounds.contains(pointInView)
        let action = gesture.up(insideBounds: insideBounds)
        if action == .fireTap {
            tapAction?()
        }
    }

    override func mouseDragged(with event: NSEvent) {
        let action = gesture.dragged(deltaX: event.deltaX, deltaY: event.deltaY)
        if action == .cancelLongPress {
            NSObject.cancelPreviousPerformRequests(
                withTarget: self,
                selector: #selector(fireLongPress),
                object: nil
            )
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil {
            NSObject.cancelPreviousPerformRequests(
                withTarget: self,
                selector: #selector(fireLongPress),
                object: nil
            )
            _ = gesture.cancel()
        }
    }

    @objc func fireLongPress() {
        guard window != nil else {
            _ = gesture.cancel()
            return
        }

        let action = gesture.longPressFired()
        if action == .fireLongPress {
            longPressAction?()
        }
    }
}
