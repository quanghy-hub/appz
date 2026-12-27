import AppKit
import AppzUI

/// Small floating pill shown at the caret of a focused text field: three icon
/// buttons (paste newest clipboard item, clipboard history, dictate). Follows `ClipboardPreviewPanel`'s
/// `AppzPopupPanel` pattern — borderless, non-activating, floating, and never takes key focus.
@MainActor
final class TextFieldPillPanel: AppzPopupPanel {
    static let buttonSize: CGFloat = 28
    static let pillSize = CGSize(width: 108, height: 36)

    private var stackView: PillStackView!
    private weak var dictateButton: PillButton?

    /// Injected by the controller; invoked after the pill hides itself.
    var onClipboardHistory: (() -> Void)?
    var onPasteNewest: (() -> Void)?
    var onDictate: (() -> Void)?
    /// Invoked when a mouse drag ends at a new position, so the controller can pin the pill there.
    var onDragEnded: ((CGPoint) -> Void)?

    init() {
        super.init(
            contentRect: NSRect(origin: .zero, size: Self.pillSize),
            resizable: false,
            movableByWindowBackground: false
        )
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        let effectView = PillContentView()
        effectView.material = .hudWindow
        effectView.blendingMode = .behindWindow
        effectView.state = .active
        effectView.wantsLayer = true
        effectView.layer?.cornerRadius = UIConstants.Layout.cornerRadius
        effectView.layer?.masksToBounds = true
        effectView.autoresizingMask = [.width, .height]
        contentView = effectView
        effectView.onDragEnded = { [weak self] origin in
            self?.onDragEnded?(origin)
        }

        let stackView = PillStackView()
        stackView.orientation = .horizontal
        stackView.spacing = 8
        stackView.edgeInsets = NSEdgeInsets(top: 4, left: 4, bottom: 4, right: 4)
        stackView.translatesAutoresizingMaskIntoConstraints = false
        effectView.addSubview(stackView)

        let pasteNewestButton = Self.makeButton(
            symbolName: "tray.and.arrow.down.fill",
            accessibilityLabel: "Paste newest clipboard item",
            tag: 2,
            target: self,
            action: #selector(handleButton(_:))
        )
        let clipboardButton = Self.makeButton(
            symbolName: "doc.on.clipboard",
            accessibilityLabel: "Clipboard history",
            tag: 0,
            target: self,
            action: #selector(handleButton(_:))
        )
        let dictateButton = Self.makeButton(
            symbolName: "mic.fill",
            accessibilityLabel: "Dictate",
            tag: 1,
            target: self,
            action: #selector(handleButton(_:))
        )
        stackView.addArrangedSubview(pasteNewestButton)
        stackView.addArrangedSubview(clipboardButton)
        stackView.addArrangedSubview(dictateButton)
        self.stackView = stackView
        self.dictateButton = dictateButton

        NSLayoutConstraint.activate([
            stackView.leadingAnchor.constraint(equalTo: effectView.leadingAnchor),
            stackView.trailingAnchor.constraint(equalTo: effectView.trailingAnchor),
            stackView.topAnchor.constraint(equalTo: effectView.topAnchor),
            stackView.bottomAnchor.constraint(equalTo: effectView.bottomAnchor),
            pasteNewestButton.widthAnchor.constraint(equalToConstant: Self.buttonSize),
            pasteNewestButton.heightAnchor.constraint(equalToConstant: Self.buttonSize),
            clipboardButton.widthAnchor.constraint(equalToConstant: Self.buttonSize),
            clipboardButton.heightAnchor.constraint(equalToConstant: Self.buttonSize),
            dictateButton.widthAnchor.constraint(equalToConstant: Self.buttonSize),
            dictateButton.heightAnchor.constraint(equalToConstant: Self.buttonSize)
        ])
    }

    /// Tints the dictate button red while dictation is recording/processing.
    func setDictationActive(_ active: Bool) {
        dictateButton?.contentTintColor = active ? .systemRed : nil
        dictateButton?.toolTip = active ? "Stop dictation" : "Dictate"
    }

    /// Positions the pill (already clamped by `CaretPlacement`) and shows it.
    func show(at origin: CGPoint) {
        stackView?.isHidden = false
        setFrame(NSRect(origin: origin, size: Self.pillSize), display: true)
        orderFrontRegardless()
    }

    /// Pill chỉ gồm 3 nút icon (không có ô nhập): không bao giờ được cướp key focus
    /// khỏi app đích (từng làm AX trỏ về `TextFieldPillPanel` / `PillButton` khi dán dictation).
    override var canBecomeKey: Bool { false }

    func hide() {
        makeFirstResponder(nil)
        orderOut(nil)
    }

    @objc private func handleButton(_ sender: NSButton) {
        let action: (() -> Void)? = switch sender.tag {
        case 0:
            onClipboardHistory
        case 2:
            onPasteNewest
        default:
            onDictate
        }
        hide()
        action?()
    }

    private static func makeButton(
        symbolName: String,
        accessibilityLabel: String,
        tag: Int,
        target: AnyObject?,
        action: Selector
    ) -> PillButton {
        let button = PillButton()
        button.tag = tag
        button.target = target
        button.action = action
        button.bezelStyle = .rounded
        button.isBordered = false
        button.controlSize = .regular
        if let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: accessibilityLabel) {
            button.image = image
            button.imageScaling = .scaleProportionallyDown
            button.imagePosition = .imageOnly
        }
        button.toolTip = accessibilityLabel
        button.setAccessibilityLabel(accessibilityLabel)
        button.setAccessibilityRole(.button)
        return button
    }
}

/// Panel content view owning pill drag handling. Buttons normally consume
/// `mouseDown` for cell tracking, so the button/stack subclasses forward
/// mouse events here instead; a tap is turned into `performClick` manually
/// in `mouseUp`.
final class PillContentView: NSVisualEffectView {
    var onDragEnded: ((NSPoint) -> Void)?

    private var dragStartScreenPoint: NSPoint?
    private var dragStartOrigin: NSPoint?
    private var isDragging = false
    /// Button hit at `mouseDown`; a tap fires only when `mouseUp` hits the
    /// same button, so a press that slides off (or onto another button)
    /// never activates anything.
    private var mouseDownHitButton: NSButton?

    override func mouseDown(with event: NSEvent) {
        dragStartScreenPoint = NSEvent.mouseLocation
        dragStartOrigin = window?.frame.origin
        isDragging = false
        mouseDownHitButton = buttonAtMouseDown(event)
        DebugLog.write("[pill-ui] down at \(NSEvent.mouseLocation)")
    }

    private func button(at viewPoint: NSPoint) -> NSButton? {
        guard var hit = hitTest(viewPoint) else { return nil }
        while hit !== self {
            if let button = hit as? NSButton { return button }
            guard let superview = hit.superview else { return nil }
            hit = superview
        }
        return nil
    }

    private func buttonAtMouseDown(_ event: NSEvent) -> NSButton? {
        button(at: convert(event.locationInWindow, from: nil))
    }

    override func mouseDragged(with _: NSEvent) {
        guard let dragStartScreenPoint, let dragStartOrigin, let window else { return }
        let current = NSEvent.mouseLocation
        let dx = current.x - dragStartScreenPoint.x
        let dy = current.y - dragStartScreenPoint.y
        if !isDragging, max(abs(dx), abs(dy)) >= 4 {
            isDragging = true
        }
        guard isDragging else { return }
        let proposed = CGPoint(x: dragStartOrigin.x + dx, y: dragStartOrigin.y + dy)
        let screen = NSScreen.screens.first { $0.frame.contains(current) } ?? NSScreen.main
        let visibleFrame = screen?.visibleFrame ?? window.frame
        let clamped = CaretPlacement.clampedOrigin(proposed, size: window.frame.size, visibleFrame: visibleFrame)
        window.setFrameOrigin(clamped)
    }

    override func mouseUp(with event: NSEvent) {
        defer {
            dragStartScreenPoint = nil
            dragStartOrigin = nil
            isDragging = false
            mouseDownHitButton = nil
        }
        if isDragging {
            DebugLog.write("[pill-ui] dragEnded origin=\(window?.frame.origin ?? .zero)")
            onDragEnded?(window?.frame.origin ?? .zero)
            return
        }
        let viewPoint = convert(event.locationInWindow, from: nil)
        guard let upButton = button(at: viewPoint), upButton === mouseDownHitButton else { return }
        DebugLog.write("[pill-ui] tap tag=\(upButton.tag)")
        upButton.performClick(nil)
    }
}

/// Forwards mouse events up to the enclosing `PillContentView`, bypassing
/// normal `NSButton` cell tracking (AppKit routes dragged/up events to the
/// originally hit view, i.e. the button).
final class PillButton: NSButton {
    override func mouseDown(with event: NSEvent) {
        if let target = pillContentView() {
            target.mouseDown(with: event)
        } else {
            super.mouseDown(with: event)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        if let target = pillContentView() {
            target.mouseDragged(with: event)
        } else {
            super.mouseDragged(with: event)
        }
    }

    override func mouseUp(with event: NSEvent) {
        if let target = pillContentView() {
            target.mouseUp(with: event)
        } else {
            super.mouseUp(with: event)
        }
    }

    private func pillContentView() -> PillContentView? {
        var view = superview
        while let current = view {
            if let contentView = current as? PillContentView {
                return contentView
            }
            view = current.superview
        }
        return nil
    }
}

/// Forwards mouse events up to the enclosing `PillContentView` (gaps between
/// buttons hit the stack, which would otherwise consume the events).
final class PillStackView: NSStackView {
    override func mouseDown(with event: NSEvent) {
        if let target = pillContentView() {
            target.mouseDown(with: event)
        } else {
            super.mouseDown(with: event)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        if let target = pillContentView() {
            target.mouseDragged(with: event)
        } else {
            super.mouseDragged(with: event)
        }
    }

    override func mouseUp(with event: NSEvent) {
        if let target = pillContentView() {
            target.mouseUp(with: event)
        } else {
            super.mouseUp(with: event)
        }
    }

    private func pillContentView() -> PillContentView? {
        var view = superview
        while let current = view {
            if let contentView = current as? PillContentView {
                return contentView
            }
            view = current.superview
        }
        return nil
    }
}
