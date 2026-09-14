import AppKit
import AppzHotKey
import SwiftUI

struct ShortcutCaptureField: NSViewRepresentable {
    @Binding var shortcutText: String

    func makeNSView(context _: Context) -> ShortcutRecorderView {
        let view = ShortcutRecorderView()
        view.onShortcut = { shortcut in
            shortcutText = shortcut.storageString
        }
        return view
    }

    func updateNSView(_ nsView: ShortcutRecorderView, context _: Context) {
        nsView.displayText = AppShortcut.parse(shortcutText)?.displayString ?? shortcutText
        nsView.onShortcut = { shortcut in
            shortcutText = shortcut.storageString
        }
    }
}

final class ShortcutRecorderView: NSView {
    var onShortcut: ((AppShortcut) -> Void)?
    var displayText: String = "" {
        didSet {
            label.stringValue = displayText.isEmpty ? "Press shortcut" : displayText
        }
    }

    private let label = NSTextField(labelWithString: "Press shortcut")
    private var highPriorityTap: AppzHighPriorityEventTap?
    private var isRecording = false {
        didSet {
            needsDisplay = true
            label.textColor = isRecording ? .controlAccentColor : .labelColor
        }
    }

    override var acceptsFirstResponder: Bool {
        true
    }

    override var focusRingType: NSFocusRingType {
        get { .default }
        set {}
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        label.alignment = .center
        label.font = .monospacedSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        setAccessibilityLabel(String(localized: "accessibility.shortcutRecorder"))
        setAccessibilityHelp(String(localized: "accessibility.shortcutRecorder.help"))
        setAccessibilityRole(.button)

        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    required init?(coder _: NSCoder) {
        nil
    }

    deinit {
        highPriorityTap?.stop()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil {
            stopHighPriorityTap()
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)

        let bounds = bounds.insetBy(dx: 0.5, dy: 0.5)
        let path = NSBezierPath(roundedRect: bounds, xRadius: 5, yRadius: 5)
        NSColor.textBackgroundColor.setFill()
        path.fill()

        (isRecording ? NSColor.controlAccentColor : NSColor.separatorColor).setStroke()
        path.lineWidth = isRecording ? 2 : 1
        path.stroke()
    }

    override func becomeFirstResponder() -> Bool {
        isRecording = true
        startHighPriorityTap()
        return true
    }

    override func resignFirstResponder() -> Bool {
        isRecording = false
        stopHighPriorityTap()
        return true
    }

    override func mouseDown(with _: NSEvent) {
        window?.makeFirstResponder(self)
    }

    /// Khởi động chặn phím quyền ưu tiên cao nhất (.cghidEventTap / .headInsertEventTap)
    /// Đảm bảo nuốt sạch phím hệ thống (Cmd+Space, Cmd+Q, etc.) trong lúc đang gán phím
    private func startHighPriorityTap() {
        guard highPriorityTap == nil else { return }

        let tap = AppzHighPriorityEventTap { [weak self] type, keyCode, flags, characters in
            guard let self else { return false }
            return MainActor.assumeIsolated {
                self.handleInterceptedEvent(type: type, keyCode: keyCode, modifierFlags: flags, characters: characters)
            }
        }
        self.highPriorityTap = tap
        tap.start()
    }

    private func stopHighPriorityTap() {
        highPriorityTap?.stop()
        highPriorityTap = nil
    }

    private func handleInterceptedEvent(
        type: NSEvent.EventType,
        keyCode: UInt16,
        modifierFlags: NSEvent.ModifierFlags,
        characters: String?
    ) -> Bool {
        guard isRecording else { return false }

        // Esc hủy recording
        if keyCode == 53 && type == .keyDown {
            window?.makeFirstResponder(nil)
            return true // Nuốt phím Esc
        }

        if type == .flagsChanged {
            // Khi người dùng bấm giữ modifier, hiển thị biểu tượng tạm thời
            let mods = modifierFlags.appzKeyModifiers
            if !mods.isEmpty {
                label.stringValue = mods.map(\.symbol).joined()
            } else {
                label.stringValue = displayText.isEmpty ? "Press shortcut" : displayText
            }
            return true // Nuốt phím modifier để không lọt ra ngoài
        }

        if type == .keyDown {
            let carbonMods = modifierFlags.carbonHotKeyModifiers
            let shortcut = AppShortcut(keyCode: UInt32(keyCode), modifiers: carbonMods)
            displayText = shortcut.displayString
            onShortcut?(shortcut)
            window?.makeFirstResponder(nil)
            return true // Nuốt phím keyDown để không kích hoạt bất kỳ app hay hệ thống nào
        }

        return false
    }

    override func keyDown(with event: NSEvent) {
        // Dự phòng khi EventTap chưa active
        if event.keyCode == 53 {
            window?.makeFirstResponder(nil)
            return
        }
        guard let shortcut = AppShortcut(event: event) else {
            NSSound.beep()
            return
        }

        displayText = shortcut.displayString
        onShortcut?(shortcut)
        window?.makeFirstResponder(nil)
    }
}
