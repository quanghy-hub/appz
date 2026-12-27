import AppKit
import AppzClipboard
import AppzHotKey
import AppzUI
import Carbon
import SwiftUI

/// Decides whether a clipboard change should surface the "open link" toast.
///
/// Only plain text that is entirely an http(s) link with a host qualifies; the URL detection itself
/// lives in `SearchURLBuilder.webURL(for:)` so the row action and the toast stay in sync.
enum ClipboardLinkToastTrigger {
    static func linkURL(for content: ClipboardContent) -> URL? {
        guard case let .text(text) = content else { return nil }
        return SearchURLBuilder.webURL(for: text)
    }
}

/// Registers the temporary global ⌥Return shortcut for the toast lifetime.
@MainActor
protocol LinkToastReturnKeyRegistering: AnyObject {
    func registerReturn(action: @escaping @MainActor () -> Void) -> UInt32?
    func unregisterReturn(_ id: UInt32)
}

/// Owns a dedicated Carbon hotkey manager: `AppHotKeyCoordinator` calls `unregisterAll()` whenever
/// settings change, which must not tear down the toast's ⌥Return shortcut mid-lifetime.
@MainActor
final class GlobalLinkToastReturnKeyRegistrar: LinkToastReturnKeyRegistering {
    private let manager: AppzGlobalHotKeyManager

    init(manager: AppzGlobalHotKeyManager = AppzGlobalHotKeyManager()) {
        self.manager = manager
    }

    func registerReturn(action: @escaping @MainActor () -> Void) -> UInt32? {
        manager.register(
            shortcut: AppzShortcut(modifiers: [.option], keyCode: UInt16(kVK_Return), keyLabel: "Return"),
            action: action
        )
    }

    func unregisterReturn(_ id: UInt32) {
        manager.unregister(id: id)
    }
}

/// One pending auto-hide; cancelling must make the scheduled action a no-op.
@MainActor
protocol LinkToastAutoHideTask: AnyObject {
    func cancel()
}

/// Schedules the toast timeout. Injected so tests can fire it without sleeping.
@MainActor
protocol LinkToastAutoHideScheduling {
    func schedule(after seconds: TimeInterval, action: @escaping @MainActor () -> Void) -> any LinkToastAutoHideTask
}

@MainActor
private final class TaskLinkToastAutoHideTask: LinkToastAutoHideTask {
    private let task: Task<Void, Never>

    init(task: Task<Void, Never>) {
        self.task = task
    }

    func cancel() {
        task.cancel()
    }
}

@MainActor
struct TaskLinkToastAutoHideScheduler: LinkToastAutoHideScheduling {
    func schedule(after seconds: TimeInterval, action: @escaping @MainActor () -> Void) -> any LinkToastAutoHideTask {
        let task = Task { @MainActor in
            do {
                try await Task.sleep(nanoseconds: UInt64(max(0, seconds) * 1_000_000_000))
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            action()
        }
        return TaskLinkToastAutoHideTask(task: task)
    }
}

/// Shows a small non-activating pill near the mouse for a copied web link, then hides it after the
/// timeout, a click, Return, or a newer clipboard change.
@MainActor
final class ClipboardLinkToastController {
    private(set) var panel: ClipboardLinkToastPanel?
    private(set) var currentURL: URL?
    private(set) var returnHotKeyID: UInt32?

    private var autoHideTask: (any LinkToastAutoHideTask)?

    private let opener: @MainActor (URL) -> Void
    private let returnKeyRegistrar: any LinkToastReturnKeyRegistering
    private let scheduler: any LinkToastAutoHideScheduling
    private let duration: TimeInterval

    init(
        opener: @escaping @MainActor (URL) -> Void = { _ = NSWorkspace.shared.open($0) },
        returnKeyRegistrar: any LinkToastReturnKeyRegistering = GlobalLinkToastReturnKeyRegistrar(),
        scheduler: any LinkToastAutoHideScheduling = TaskLinkToastAutoHideScheduler(),
        duration: TimeInterval = UIConstants.Timing.linkToastDuration
    ) {
        self.opener = opener
        self.returnKeyRegistrar = returnKeyRegistrar
        self.scheduler = scheduler
        self.duration = duration
    }

    /// Entry point for `ClipboardManager.onNewItem`: links replace the toast, anything else hides it.
    func handleClipboardChange(_ content: ClipboardContent) {
        guard let url = ClipboardLinkToastTrigger.linkURL(for: content) else {
            hide()
            return
        }
        show(url)
    }

    func show(_ url: URL) {
        // Replacing always starts from a clean slate so the old timer/hotkey can never fire.
        hide()

        currentURL = url
        let panel = panel ?? ClipboardLinkToastPanel()
        self.panel = panel
        panel.onClick = { [weak self] in self?.openLink() }
        panel.present(accessibilityLabel: L10n.string("clipz.row.openLink"))

        returnHotKeyID = returnKeyRegistrar.registerReturn { [weak self] in
            self?.openLink()
        }
        autoHideTask = scheduler.schedule(after: duration) { [weak self] in
            self?.hide()
        }
    }

    /// A single click or Return: hide first so the URL is consumed exactly once, then open it.
    func openLink() {
        guard let url = currentURL else { return }
        hide()
        opener(url)
    }

    func hide() {
        autoHideTask?.cancel()
        autoHideTask = nil

        if let returnHotKeyID {
            returnKeyRegistrar.unregisterReturn(returnHotKeyID)
            self.returnHotKeyID = nil
        }

        currentURL = nil
        panel?.orderOut(nil)
    }
}

/// Borderless, non-activating pill. It never becomes key, so showing it cannot steal focus.
final class ClipboardLinkToastPanel: AppzPopupPanel {
    static let size = NSSize(width: 64, height: 32)

    private let hostingView: NSHostingView<ClipboardLinkToastView>
    private let clickView: ClipboardLinkToastClickView
    var onClick: (() -> Void)? {
        get { clickView.action }
        set { clickView.action = newValue }
    }

    init() {
        hostingView = NSHostingView(rootView: ClipboardLinkToastView())
        clickView = ClipboardLinkToastClickView()

        super.init(contentRect: NSRect(origin: .zero, size: Self.size))
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        hasShadow = true

        let container = NSView(frame: NSRect(origin: .zero, size: Self.size))
        hostingView.frame = container.bounds
        hostingView.autoresizingMask = [.width, .height]
        clickView.frame = container.bounds
        clickView.autoresizingMask = [.width, .height]

        container.addSubview(hostingView)
        // Above the hosting view so the very first click lands on the click catcher.
        container.addSubview(clickView)
        contentView = container
    }

    override var canBecomeKey: Bool {
        false
    }

    override var canBecomeMain: Bool {
        false
    }

    func present(accessibilityLabel: String) {
        clickView.accessibilityText = accessibilityLabel
        clickView.toolTip = accessibilityLabel
        setFrame(
            PanelFrameClamping.panelFrameNearMouse(size: Self.size, xOffset: 8, yOffset: 8),
            display: true
        )
        orderFrontRegardless()
    }
}

/// Click catcher: `acceptsFirstMouse` makes a click work even though the app stays inactive.
final class ClipboardLinkToastClickView: NSView {
    var action: (() -> Void)?
    var accessibilityText = "" {
        didSet { setAccessibilityLabel(accessibilityText) }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityEnabled(true)
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityEnabled(true)
    }

    override func acceptsFirstMouse(for _: NSEvent?) -> Bool {
        true
    }

    override func mouseDown(with _: NSEvent) {
        action?()
    }

    override func accessibilityLabel() -> String? {
        accessibilityText
    }

    override func accessibilityPerformPress() -> Bool {
        guard let action else { return false }
        action()
        return true
    }
}

/// Visual pill: link arrow plus a tiny ⌥Return hint. The AppKit click view owns accessibility.
struct ClipboardLinkToastView: View {
    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "arrow.up.right")
                .font(.system(size: 12, weight: .semibold))
            Text("⌥↵")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.secondary)
        }
        .frame(width: ClipboardLinkToastPanel.size.width, height: ClipboardLinkToastPanel.size.height)
        .background(MacVisualEffectView().cornerRadius(ClipboardLinkToastPanel.size.height / 2))
        .clipShape(Capsule())
        .overlay(
            Capsule().strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        )
        .accessibilityHidden(true)
    }
}
