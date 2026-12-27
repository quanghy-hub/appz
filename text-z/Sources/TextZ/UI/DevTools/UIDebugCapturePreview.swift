#if DEBUG
    import AppKit
    import SwiftUI

    struct UIDebugCapturePreview: NSViewRepresentable {
        var image: NSImage?
        @Binding var issues: [UIDebugIssue]
        @Binding var selectedIssueID: UUID?

        func makeCoordinator() -> Coordinator {
            Coordinator(issues: $issues, selectedIssueID: $selectedIssueID)
        }

        func makeNSView(context: Context) -> UIDebugCapturePreviewNSView {
            let view = UIDebugCapturePreviewNSView()
            view.onRectangleChanged = { start, end, imageRect in
                context.coordinator.setSelectedIssueRect(from: start, to: end, in: imageRect)
            }
            view.onPendingCornerChanged = { point in
                context.coordinator.pendingCorner = point
            }
            return view
        }

        func updateNSView(_ nsView: UIDebugCapturePreviewNSView, context: Context) {
            applyUpdates(to: nsView, coordinator: context.coordinator)
        }

        func applyUpdates(
            to nsView: UIDebugCapturePreviewNSView,
            coordinator: Coordinator
        ) {
            // So với giá trị lần update trước (không phải Binding của coordinator — nó cùng nguồn
            // với `$selectedIssueID` nên luôn bằng nhau và pending corner không bao giờ reset).
            if coordinator.lastSelectedIssueID != selectedIssueID {
                coordinator.pendingCorner = nil
                nsView.resetPendingCorner()
            }
            coordinator.lastSelectedIssueID = selectedIssueID
            coordinator.issues = $issues
            coordinator.selectedIssueID = $selectedIssueID
            nsView.image = image
            nsView.issues = issues
            nsView.selectedIssueID = selectedIssueID
            nsView.pendingCorner = coordinator.pendingCorner
            nsView.needsDisplay = true
        }

        final class Coordinator {
            var issues: Binding<[UIDebugIssue]>
            var selectedIssueID: Binding<UUID?>
            /// Giá trị selectedIssueID của lần update trước; là mốc thật để phát hiện đổi lựa chọn.
            var lastSelectedIssueID: UUID?
            var pendingCorner: CGPoint?

            init(issues: Binding<[UIDebugIssue]>, selectedIssueID: Binding<UUID?>) {
                self.issues = issues
                self.selectedIssueID = selectedIssueID
            }

            func setSelectedIssueRect(from start: CGPoint, to end: CGPoint, in imageRect: CGRect) {
                guard let selectedID = selectedIssueID.wrappedValue,
                      let index = issues.wrappedValue.firstIndex(where: { $0.id == selectedID }) else { return }
                issues.wrappedValue[index].normalizedRect = UIDebugGeometry.normalizedRect(from: start, to: end, in: imageRect)
            }
        }
    }

    final class UIDebugCapturePreviewNSView: NSView {
        var image: NSImage?
        var issues: [UIDebugIssue] = []
        var selectedIssueID: UUID?
        var pendingCorner: CGPoint?
        var onRectangleChanged: ((CGPoint, CGPoint, CGRect) -> Void)?
        var onPendingCornerChanged: ((CGPoint?) -> Void)?

        private(set) var stateMachine = UIDebugDragStateMachine()
        private(set) var dragTrackingTimer: Timer?

        func resetPendingCorner() {
            stateMachine.resetPendingCorner()
            pendingCorner = nil
            needsDisplay = true
        }

        override var isFlipped: Bool {
            true
        }

        override var acceptsFirstResponder: Bool {
            true
        }

        override var mouseDownCanMoveWindow: Bool {
            false
        }

        override func acceptsFirstMouse(for _: NSEvent?) -> Bool {
            true
        }

        override func draw(_ dirtyRect: NSRect) {
            super.draw(dirtyRect)
            drawBackground()

            guard let image else {
                drawEmptyState()
                return
            }

            let imageRect = fittedImageRect(for: image)
            image.draw(in: imageRect)
            drawIssueOverlays(in: imageRect)
            drawPendingCorner()
        }

        override func mouseDown(with event: NSEvent) {
            guard let image,
                  fittedImageRect(for: image).contains(localPoint(from: event))
            else {
                return
            }

            let point = localPoint(from: event)
            stateMachine.startDrag(at: point)
            window?.makeFirstResponder(self)
            startDragTracking()
        }

        override func mouseDragged(with event: NSEvent) {
            guard let image, stateMachine.dragStart != nil else { return }

            let imageRect = fittedImageRect(for: image)
            updateDrag(to: clamped(localPoint(from: event), to: imageRect), in: imageRect)
        }

        override func mouseUp(with event: NSEvent) {
            guard let image else { return }

            let imageRect = fittedImageRect(for: image)
            finishDrag(at: clamped(localPoint(from: event), to: imageRect), in: imageRect)
        }

        func startDragTracking() {
            dragTrackingTimer?.invalidate()
            dragTrackingTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
                guard let self else { return }
                Task { @MainActor in
                    self.trackCurrentMousePosition()
                }
            }
            RunLoop.main.add(dragTrackingTimer!, forMode: .common)
        }

        @MainActor
        func trackCurrentMousePosition() {
            guard let image,
                  stateMachine.dragStart != nil
            else {
                stopDragTracking()
                return
            }

            let imageRect = fittedImageRect(for: image)
            let current = clamped(currentMousePoint(), to: imageRect)
            if NSEvent.pressedMouseButtons & 1 == 0 {
                finishDrag(at: current, in: imageRect)
                return
            }

            updateDrag(to: current, in: imageRect)
        }

        func updateDrag(to current: CGPoint, in imageRect: CGRect) {
            let action = stateMachine.updateDrag(to: current)
            switch action {
            case let .updateDrag(start, current):
                pendingCorner = nil
                onPendingCornerChanged?(nil)
                onRectangleChanged?(start, current, imageRect)
                needsDisplay = true
            default:
                break
            }
        }

        func finishDrag(at point: CGPoint, in imageRect: CGRect) {
            stopDragTracking()
            guard stateMachine.dragStart != nil else { return }

            let action = stateMachine.finishDrag(at: point)
            switch action {
            case let .setRectangle(start, end):
                pendingCorner = nil
                onPendingCornerChanged?(nil)
                onRectangleChanged?(start, end, imageRect)
            case let .setPendingCorner(corner):
                pendingCorner = corner
                onPendingCornerChanged?(corner)
            case .none, .updateDrag:
                break
            }

            needsDisplay = true
        }

        func stopDragTracking() {
            dragTrackingTimer?.invalidate()
            dragTrackingTimer = nil
        }

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            // Stop the 60 Hz polling timer when the view leaves a window (e.g. debug
            // panel closed mid-drag) so it doesn't keep firing against a detached view.
            if newWindow == nil {
                stopDragTracking()
            }
            super.viewWillMove(toWindow: newWindow)
        }

        private func drawBackground() {
            NSColor.windowBackgroundColor.setFill()
            bounds.fill()
        }

        private func drawEmptyState() {
            let symbolRect = NSRect(x: bounds.midX - 17, y: bounds.midY - 42, width: 34, height: 34)
            let textRect = NSRect(x: bounds.midX - 80, y: bounds.midY, width: 160, height: 24)
            let symbol = NSImage(systemSymbolName: "camera.viewfinder", accessibilityDescription: nil)
            symbol?.draw(in: symbolRect)

            let paragraph = NSMutableParagraphStyle()
            paragraph.alignment = .center
            let attributes: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 13, weight: .semibold),
                .foregroundColor: NSColor.secondaryLabelColor,
                .paragraphStyle: paragraph
            ]
            NSString(string: "No capture").draw(in: textRect, withAttributes: attributes)
        }

        private func drawIssueOverlays(in imageRect: CGRect) {
            for issue in issues {
                guard let normalizedRect = issue.normalizedRect else { continue }
                let rect = denormalized(normalizedRect, in: imageRect)
                NSColor.systemRed.setStroke()
                let path = NSBezierPath(rect: rect)
                path.lineWidth = issue.id == selectedIssueID ? 2 : 1
                path.stroke()
                drawBadge(number: issue.number, near: rect)
            }
        }

        private func drawBadge(number: Int, near rect: CGRect) {
            let badgeRect = NSRect(x: rect.minX + 4, y: rect.minY + 4, width: 24, height: 22)
            NSColor.systemRed.setFill()
            NSBezierPath(roundedRect: badgeRect, xRadius: 4, yRadius: 4).fill()

            let paragraph = NSMutableParagraphStyle()
            paragraph.alignment = .center
            let attributes: [NSAttributedString.Key: Any] = [
                .font: NSFont.boldSystemFont(ofSize: 14),
                .foregroundColor: NSColor.white,
                .paragraphStyle: paragraph
            ]
            NSString(string: "\(number)").draw(in: badgeRect.insetBy(dx: 0, dy: 2), withAttributes: attributes)
        }

        private func drawPendingCorner() {
            guard let pendingCorner else { return }
            NSColor.systemRed.setFill()
            NSBezierPath(ovalIn: NSRect(x: pendingCorner.x - 5, y: pendingCorner.y - 5, width: 10, height: 10)).fill()
        }

        private func fittedImageRect(for image: NSImage) -> CGRect {
            UIDebugGeometry.fittedImageRect(imageSize: image.size, bounds: bounds)
        }

        private func denormalized(_ rect: CGRect, in imageRect: CGRect) -> CGRect {
            UIDebugGeometry.denormalized(rect, in: imageRect)
        }

        private func localPoint(from event: NSEvent) -> CGPoint {
            clamped(convert(event.locationInWindow, from: nil), to: bounds)
        }

        private func currentMousePoint() -> CGPoint {
            guard let window else { return .zero }
            let windowPoint = window.convertPoint(fromScreen: NSEvent.mouseLocation)
            return clamped(convert(windowPoint, from: nil), to: bounds)
        }

        private func clamped(_ point: CGPoint, to rect: CGRect) -> CGPoint {
            UIDebugGeometry.clamped(point, to: rect)
        }
    }
#endif
