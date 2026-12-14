import AppKit
import Testing

// MARK: - Fakes

/// Fake event tap that records start/stop calls without touching the system.
final class FakeEventTap: EventTapLifecycle, @unchecked Sendable {
    var startCount = 0
    var stopCount = 0
    var capturedHandler: SmartPasteEventHandler?
    var isSystemWide: Bool

    init(handler: SmartPasteEventHandler?, systemWide: Bool = true) {
        capturedHandler = handler
        isSystemWide = systemWide
    }

    func start() {
        startCount += 1
    }

    func stop() {
        stopCount += 1
    }
}

/// Fake permission provider.
@MainActor
final class FakeSmartPastePermProvider: SmartPastePermissionProvider {
    var isAccessibilityGranted: Bool
    var permissionsWindowShownCount = 0

    init(granted: Bool) {
        isAccessibilityGranted = granted
    }

    func showPermissionsWindow() {
        permissionsWindowShownCount += 1
    }
}

// MARK: - Tests

@Suite("SmartPasteController")
@MainActor
struct SmartPasteControllerTests {
    // MARK: setEnabled – permission guard

    @Test("setEnabled(true) without Accessibility shows permission window and installs no tap")
    func noTapWithoutAccessibility() {
        let perm = FakeSmartPastePermProvider(granted: false)
        var tapInstalled = false
        let ctrl = SmartPasteController(
            permissionManager: perm,
            tapFactory: { handler in
                tapInstalled = true
                return FakeEventTap(handler: handler)
            },
            frontmostBundleID: { nil },
            clipboardImageOnly: { false },
            postControlV: { false }
        )
        ctrl.setEnabled(true)
        #expect(perm.permissionsWindowShownCount == 1)
        #expect(tapInstalled == false, "tap factory must not be called when Accessibility is not granted")
    }

    @Test("setEnabled(true) with Accessibility installs exactly one tap and starts it")
    func installsTapWhenGranted() throws {
        var tapInstances = 0
        let perm = FakeSmartPastePermProvider(granted: true)
        var lastTap: FakeEventTap?

        let ctrl = SmartPasteController(
            permissionManager: perm,
            tapFactory: { handler in
                tapInstances += 1
                let t = FakeEventTap(handler: handler)
                lastTap = t
                return t
            },
            frontmostBundleID: { nil },
            clipboardImageOnly: { false },
            postControlV: { false }
        )
        ctrl.setEnabled(true)
        #expect(tapInstances == 1)
        let tap = try #require(lastTap)
        #expect(tap.startCount == 1)
    }

    @Test("second setEnabled(true) is a no-op when tap is already installed")
    func doubleEnableIsNoop() {
        var tapInstances = 0
        let perm = FakeSmartPastePermProvider(granted: true)

        let ctrl = SmartPasteController(
            permissionManager: perm,
            tapFactory: { handler in
                tapInstances += 1
                return FakeEventTap(handler: handler)
            },
            frontmostBundleID: { nil },
            clipboardImageOnly: { false },
            postControlV: { false }
        )
        ctrl.setEnabled(true)
        ctrl.setEnabled(true)
        #expect(tapInstances == 1, "tap factory must be called only once")
    }

    @Test("setEnabled(false) stops and releases the tap")
    func disableStopsTap() throws {
        let perm = FakeSmartPastePermProvider(granted: true)
        var capturedTap: FakeEventTap?

        let ctrl = SmartPasteController(
            permissionManager: perm,
            tapFactory: { handler in
                let t = FakeEventTap(handler: handler)
                capturedTap = t
                return t
            },
            frontmostBundleID: { nil },
            clipboardImageOnly: { false },
            postControlV: { false }
        )
        ctrl.setEnabled(true)
        let tap = try #require(capturedTap)
        #expect(tap.startCount == 1)

        ctrl.setEnabled(false)
        #expect(tap.stopCount == 1)
    }

    // MARK: Event handler – routing

    @Test("Cmd+V in terminal with image-only clipboard is consumed and Ctrl+V is posted")
    func cmdVInTerminalImageOnly() throws {
        var postCalled = 0
        let perm = FakeSmartPastePermProvider(granted: true)
        var capturedHandler: SmartPasteEventHandler?

        let ctrl = SmartPasteController(
            permissionManager: perm,
            tapFactory: { handler in
                capturedHandler = handler
                return FakeEventTap(handler: handler)
            },
            frontmostBundleID: { "be.zenjoy.zentty" },
            clipboardImageOnly: { true },
            postControlV: {
                postCalled += 1
                return true
            }
        )
        ctrl.setEnabled(true)
        let handler = try #require(capturedHandler)

        let consumed = handler(.keyDown, SmartPasteRule.keyCodeV, NSEvent.ModifierFlags.command, nil)
        #expect(consumed == true)
        #expect(postCalled == 1)
    }

    @Test("Cmd+V in terminal with image-only clipboard but CGEvent creation fails: let Cmd+V through")
    func cmdVCGEventCreationFailure() throws {
        var postCalled = 0
        let perm = FakeSmartPastePermProvider(granted: true)
        var capturedHandler: SmartPasteEventHandler?

        let ctrl = SmartPasteController(
            permissionManager: perm,
            tapFactory: { handler in
                capturedHandler = handler
                return FakeEventTap(handler: handler)
            },
            frontmostBundleID: { "be.zenjoy.zentty" },
            clipboardImageOnly: { true },
            postControlV: {
                postCalled += 1
                return false // simulate CGEvent creation failure
            }
        )
        ctrl.setEnabled(true)
        let handler = try #require(capturedHandler)

        let consumed = handler(.keyDown, SmartPasteRule.keyCodeV, NSEvent.ModifierFlags.command, nil)
        #expect(consumed == false, "must NOT consume Cmd+V when Ctrl+V could not be created")
        #expect(postCalled == 1, "postControlV must be attempted exactly once")
    }

    @Test("text-only clipboard passes through untouched")
    func textClipboardPassesThrough() throws {
        let perm = FakeSmartPastePermProvider(granted: true)
        var capturedHandler: SmartPasteEventHandler?

        let ctrl = SmartPasteController(
            permissionManager: perm,
            tapFactory: { handler in
                capturedHandler = handler
                return FakeEventTap(handler: handler)
            },
            frontmostBundleID: { "be.zenjoy.zentty" },
            clipboardImageOnly: { false }, // clipboard has text → not image-only
            postControlV: { true }
        )
        ctrl.setEnabled(true)
        let handler = try #require(capturedHandler)

        let consumed = handler(.keyDown, SmartPasteRule.keyCodeV, NSEvent.ModifierFlags.command, nil)
        #expect(consumed == false)
    }

    @Test("non-terminal frontmost app passes through")
    func nonTerminalPassesThrough() throws {
        var postCalled = 0
        let perm = FakeSmartPastePermProvider(granted: true)
        var capturedHandler: SmartPasteEventHandler?

        let ctrl = SmartPasteController(
            permissionManager: perm,
            tapFactory: { handler in
                capturedHandler = handler
                return FakeEventTap(handler: handler)
            },
            frontmostBundleID: { "com.apple.Safari" },
            clipboardImageOnly: { true },
            postControlV: {
                postCalled += 1
                return true
            }
        )
        ctrl.setEnabled(true)
        let handler = try #require(capturedHandler)

        let consumed = handler(.keyDown, SmartPasteRule.keyCodeV, NSEvent.ModifierFlags.command, nil)
        #expect(consumed == false)
        #expect(postCalled == 0)
    }

    @Test("a key other than V with Command passes through")
    func nonVKeyPassesThrough() throws {
        let perm = FakeSmartPastePermProvider(granted: true)
        var capturedHandler: SmartPasteEventHandler?

        let ctrl = SmartPasteController(
            permissionManager: perm,
            tapFactory: { handler in
                capturedHandler = handler
                return FakeEventTap(handler: handler)
            },
            frontmostBundleID: { "be.zenjoy.zentty" },
            clipboardImageOnly: { true },
            postControlV: { true }
        )
        ctrl.setEnabled(true)
        let handler = try #require(capturedHandler)

        // keyCode 8 = C, not V
        let consumed = handler(.keyDown, 8, NSEvent.ModifierFlags.command, nil)
        #expect(consumed == false)
    }

    @Test("Cmd+V without Command modifier passes through")
    func noCommandModifierPassesThrough() throws {
        let perm = FakeSmartPastePermProvider(granted: true)
        var capturedHandler: SmartPasteEventHandler?

        let ctrl = SmartPasteController(
            permissionManager: perm,
            tapFactory: { handler in
                capturedHandler = handler
                return FakeEventTap(handler: handler)
            },
            frontmostBundleID: { "be.zenjoy.zentty" },
            clipboardImageOnly: { true },
            postControlV: { true }
        )
        ctrl.setEnabled(true)
        let handler = try #require(capturedHandler)

        let consumed = handler(.keyDown, SmartPasteRule.keyCodeV, NSEvent.ModifierFlags.control, nil)
        #expect(consumed == false)
    }

    @Test("key-up events pass through")
    func keyUpPassesThrough() throws {
        let perm = FakeSmartPastePermProvider(granted: true)
        var capturedHandler: SmartPasteEventHandler?

        let ctrl = SmartPasteController(
            permissionManager: perm,
            tapFactory: { handler in
                capturedHandler = handler
                return FakeEventTap(handler: handler)
            },
            frontmostBundleID: { "be.zenjoy.zentty" },
            clipboardImageOnly: { true },
            postControlV: { true }
        )
        ctrl.setEnabled(true)
        let handler = try #require(capturedHandler)

        let consumed = handler(.keyUp, SmartPasteRule.keyCodeV, NSEvent.ModifierFlags.command, nil)
        #expect(consumed == false)
    }
}

// MARK: - SmartPasteController local-monitor tap tests

//
// The non-system-wide tap fallback is log-only now (no `warning` property):
// the tap still installs and works locally, and disable/enable still cycle it.

@Suite("SmartPasteController.localMonitorTap")
@MainActor
struct SmartPasteControllerLocalMonitorTapTests {
    @Test("non-system-wide tap still installs and starts")
    func localMonitorTapInstalls() throws {
        let perm = FakeSmartPastePermProvider(granted: true)
        var captured: FakeEventTap?
        let ctrl = SmartPasteController(
            permissionManager: perm,
            tapFactory: { handler in
                let tap = FakeEventTap(handler: handler, systemWide: false)
                captured = tap
                return tap
            },
            frontmostBundleID: { nil },
            clipboardImageOnly: { false },
            postControlV: { false }
        )
        ctrl.setEnabled(true)
        #expect(try #require(captured).startCount == 1)
    }

    @Test("disable stops a local-monitor tap")
    func disableStopsLocalMonitorTap() throws {
        let perm = FakeSmartPastePermProvider(granted: true)
        var captured: FakeEventTap?
        let ctrl = SmartPasteController(
            permissionManager: perm,
            tapFactory: { handler in
                let tap = FakeEventTap(handler: handler, systemWide: false)
                captured = tap
                return tap
            },
            frontmostBundleID: { nil },
            clipboardImageOnly: { false },
            postControlV: { false }
        )
        ctrl.setEnabled(true)
        ctrl.setEnabled(false)
        #expect(try #require(captured).stopCount == 1)
    }

    @Test("re-enable after disable installs a fresh tap")
    func reEnableInstallsFreshTap() {
        let perm = FakeSmartPastePermProvider(granted: true)
        var madeSystemWide = false
        var instances = 0
        let ctrl = SmartPasteController(
            permissionManager: perm,
            tapFactory: { handler in
                instances += 1
                return FakeEventTap(handler: handler, systemWide: madeSystemWide)
            },
            frontmostBundleID: { nil },
            clipboardImageOnly: { false },
            postControlV: { false }
        )
        ctrl.setEnabled(true)
        ctrl.setEnabled(false)
        madeSystemWide = true
        ctrl.setEnabled(true)
        #expect(instances == 2)
    }
}
