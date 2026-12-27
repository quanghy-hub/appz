import AppKit
import AppzHotKey
import Testing

@MainActor
struct AppzShortcutMonitorTests {
    private let ctrlOptionZ = AppzShortcut(modifiers: [.control, .option], keyCode: 6, keyLabel: "Z")

    @Test
    func matchingShortcutKeyDownAndKeyUpAreSwallowed() {
        let monitor = AppzShortcutMonitor()
        monitor.update(shortcut: ctrlOptionZ)

        var presses = 0
        var releases = 0
        var taps = 0
        monitor.onPress = { presses += 1 }
        monitor.onRelease = { releases += 1 }
        monitor.onTap = { taps += 1 }

        #expect(monitor.handle(type: .keyDown, keyCode: 6, flags: [.control, .option]))
        // Key repeat while holding must also be swallowed without re-firing onPress.
        #expect(monitor.handle(type: .keyDown, keyCode: 6, flags: [.control, .option]))
        // Modifier may be released before the main key; keyUp must still be swallowed.
        #expect(monitor.handle(type: .keyUp, keyCode: 6, flags: []))

        #expect(presses == 1)
        #expect(releases == 1)
        #expect(taps == 1)
    }

    @Test
    func nonMatchingKeysAndEscapePassThrough() {
        let monitor = AppzShortcutMonitor()
        monitor.update(shortcut: ctrlOptionZ)

        var cancels = 0
        monitor.isBusy = { true }
        monitor.onCancel = { cancels += 1 }

        #expect(!monitor.handle(type: .keyDown, keyCode: 6, flags: []))
        #expect(!monitor.handle(type: .keyDown, keyCode: 6, flags: [.command]))
        #expect(!monitor.handle(type: .keyDown, keyCode: 6, flags: [.control]))
        #expect(!monitor.handle(type: .keyUp, keyCode: 6, flags: []))
        #expect(!monitor.handle(type: .keyDown, keyCode: 53, flags: []))
        #expect(!monitor.handle(type: .keyUp, keyCode: 53, flags: []))

        #expect(cancels == 1)
    }

    @Test
    func chordPassesThroughOtherKeyAndSwallowsMatchedRelease() {
        let monitor = AppzShortcutMonitor()
        monitor.update(shortcut: ctrlOptionZ)

        var chords = 0
        var taps = 0
        var releases = 0
        monitor.onChord = { chords += 1 }
        monitor.onTap = { taps += 1 }
        monitor.onRelease = { releases += 1 }

        #expect(monitor.handle(type: .keyDown, keyCode: 6, flags: [.control, .option]))
        #expect(!monitor.handle(type: .keyDown, keyCode: 51, flags: [.control, .option]))
        #expect(monitor.handle(type: .keyUp, keyCode: 6, flags: [.control, .option]))

        #expect(chords == 1)
        #expect(taps == 0)
        #expect(releases == 0)
    }

    @Test
    func disabledShortcutPassesEverythingThrough() {
        let monitor = AppzShortcutMonitor()
        monitor.update(shortcut: nil)

        #expect(!monitor.handle(type: .keyDown, keyCode: 6, flags: [.control, .option]))
        #expect(!monitor.handle(type: .keyUp, keyCode: 6, flags: [.control, .option]))
    }

    @Test
    func escapeWhileHeldPreventsTapOnRelease() {
        let monitor = AppzShortcutMonitor()
        monitor.update(shortcut: ctrlOptionZ)

        var cancels = 0
        var taps = 0
        var releases = 0
        monitor.isBusy = { true }
        monitor.onCancel = { cancels += 1 }
        monitor.onTap = { taps += 1 }
        monitor.onRelease = { releases += 1 }

        #expect(monitor.handle(type: .keyDown, keyCode: 6, flags: [.control, .option]))
        #expect(!monitor.handle(type: .keyDown, keyCode: 53, flags: []))
        #expect(!monitor.handle(type: .keyUp, keyCode: 53, flags: []))
        #expect(monitor.handle(type: .keyUp, keyCode: 6, flags: [.control, .option]))

        #expect(cancels == 1)
        #expect(taps == 0)
        #expect(releases == 0)
    }
}
