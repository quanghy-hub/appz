import AppKit
import AppzHotKey
import os.log

// MARK: - Seam protocols

/// Abstracts the permission checks SmartPasteController needs.
@MainActor
protocol SmartPastePermissionProvider: AnyObject {
    var isAccessibilityGranted: Bool { get }
    func showPermissionsWindow()
}

extension PermissionManager: SmartPastePermissionProvider {}

/// Abstracts the event tap lifecycle so tests can inject a fake.
protocol EventTapLifecycle: AnyObject {
    func start()
    func stop()
    /// True when the tap intercepts system-wide events (HID or session tap).
    var isSystemWide: Bool { get }
}

/// Event handler signature matching AppzHighPriorityEventTap.EventHandler.
typealias SmartPasteEventHandler = @Sendable (NSEvent.EventType, UInt16, NSEvent.ModifierFlags, String?) -> Bool

/// Factory that creates the event tap and wires the handler.
typealias EventTapFactory = (@escaping SmartPasteEventHandler) -> EventTapLifecycle

/// Returns the bundle identifier of the current frontmost application.
typealias FrontmostBundleIDProvider = () -> String?

/// Returns whether the clipboard contains only an image (no text).
typealias ClipboardImageOnlyChecker = () -> Bool

/// Posts a Ctrl+V key-down then key-up into the HID session.
/// Returns `true` if both events were created and posted successfully.
typealias ControlVPoster = () -> Bool

// MARK: - Live conformance

extension AppzHighPriorityEventTap: EventTapLifecycle {
    public var isSystemWide: Bool {
        mode == .hidTap || mode == .sessionTap
    }
}

// MARK: - SmartPasteController

/// Enables/disables the SmartPaste event tap.
/// Requires Accessibility permission; if absent the permission window is shown and the tap is not installed.
@MainActor
final class SmartPasteController {
    // MARK: Dependencies

    private let permissionManager: SmartPastePermissionProvider
    private let tapFactory: EventTapFactory
    private let frontmostBundleID: FrontmostBundleIDProvider
    private let clipboardImageOnly: ClipboardImageOnlyChecker
    private let postControlV: ControlVPoster
    private let log = Logger(subsystem: "seek.smartpaste", category: "SmartPasteController")

    // MARK: State

    private var tap: EventTapLifecycle?
    /// Non-nil when the installed tap is not system-wide (local-monitor fallback).
    private(set) var warning: String?

    // MARK: Init

    /// Production initialiser – all live defaults wired up.
    init(permissionManager: PermissionManager) {
        self.permissionManager = permissionManager as SmartPastePermissionProvider
        tapFactory = { handler in AppzHighPriorityEventTap(onEvent: handler) }
        frontmostBundleID = { NSWorkspace.shared.frontmostApplication?.bundleIdentifier }
        clipboardImageOnly = {
            let pb = NSPasteboard.general
            return NSImage.canInit(with: pb) && pb.string(forType: .string) == nil
        }
        postControlV = {
            let source = CGEventSource(stateID: .privateState)
            guard
                let down = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(SmartPasteRule.keyCodeV), keyDown: true),
                let up = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(SmartPasteRule.keyCodeV), keyDown: false)
            else { return false }
            down.flags = .maskControl
            up.flags = .maskControl
            down.post(tap: .cgSessionEventTap)
            up.post(tap: .cgSessionEventTap)
            return true
        }
    }

    /// Testable initialiser – inject all seams.
    init(
        permissionManager: SmartPastePermissionProvider,
        tapFactory: @escaping EventTapFactory,
        frontmostBundleID: @escaping FrontmostBundleIDProvider,
        clipboardImageOnly: @escaping ClipboardImageOnlyChecker,
        postControlV: @escaping ControlVPoster
    ) {
        self.permissionManager = permissionManager
        self.tapFactory = tapFactory
        self.frontmostBundleID = frontmostBundleID
        self.clipboardImageOnly = clipboardImageOnly
        self.postControlV = postControlV
    }

    // MARK: Public API

    func setEnabled(_ enabled: Bool) {
        guard enabled else {
            tap?.stop()
            tap = nil
            warning = nil
            return
        }
        guard tap == nil else { return }
        guard permissionManager.isAccessibilityGranted else {
            permissionManager.showPermissionsWindow()
            return
        }
        installTap()
    }

    // MARK: Private

    private func installTap() {
        let newTap = tapFactory { [weak self] type, keyCode, modifiers, _ in
            guard SmartPasteRule.isCommandV(type: type, keyCode: keyCode, modifiers: modifiers) else { return false }
            return MainActor.assumeIsolated { self?.remapIfImageOnly() ?? false }
        }
        newTap.start()
        tap = newTap
        if newTap.isSystemWide {
            warning = nil
        } else {
            let msg = "SmartPaste chỉ hoạt động trong cửa sổ của Seek: không tạo được event tap toàn hệ thống (kiểm tra quyền Trợ năng)"
            warning = msg
            log.warning("\(msg, privacy: .public)")
        }
    }

    /// Returns `true` when Cmd+V was consumed and Ctrl+V was posted successfully.
    private func remapIfImageOnly() -> Bool {
        guard SmartPasteRule.isTerminal(frontmostBundleID()), clipboardImageOnly() else { return false }
        let posted = postControlV()
        if !posted {
            log.warning("SmartPaste: failed to create CGEvent for Ctrl+V – letting original Cmd+V through")
        }
        return posted
    }
}
