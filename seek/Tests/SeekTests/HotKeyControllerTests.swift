import AppzHotKey
import Foundation
import Testing

// MARK: - HotKeyControllerTests (B3)

// Tests use injected registrar/unregistrar closures — no real Carbon hotkeys registered.

@MainActor
@Suite("SeekHotKeyController")
struct HotKeyControllerTests {
    // MARK: - Shortcut constants

    private static let cmdOptionK = AppzShortcut(modifiers: [.command, .option], keyCode: 40, keyLabel: "K")
    private static let cmdOptionP = AppzShortcut(modifiers: [.command, .option], keyCode: 35, keyLabel: "P")
    private static let noModifiers = AppzShortcut(modifiers: [], keyCode: 2, keyLabel: "D")
    private static let emptyLabel = AppzShortcut(modifiers: [.command], keyCode: 55, keyLabel: "")
    private static let functionOnly = AppzShortcut(modifiers: [.function], keyCode: 49, keyLabel: "Space")

    // MARK: - Fake registrar (reference type so closures can mutate it)

    @MainActor
    private final class RegistrarBox {
        var registrations: [(id: UInt32, shortcut: AppzShortcut)] = []
        var unregistrations: [UInt32] = []
        var nextID: UInt32 = 1
        /// When non-nil, registrations for this specific shortcut will fail.
        var failShortcut: AppzShortcut?

        func makeController() -> SeekHotKeyController {
            SeekHotKeyController(
                onTrigger: {},
                registrar: { [self] shortcut, _ in
                    if failShortcut == shortcut {
                        return nil
                    }
                    let id = nextID
                    nextID += 1
                    registrations.append((id: id, shortcut: shortcut))
                    return id
                },
                unregistrar: { [self] id in
                    unregistrations.append(id)
                }
            )
        }
    }

    // MARK: - Tests

    @Test func validShortcutRegistersAndBecomesCurrent() {
        let box = RegistrarBox()
        let ctrl = box.makeController()

        let result = ctrl.apply(Self.cmdOptionK)

        #expect(result == true)
        #expect(ctrl.current == Self.cmdOptionK)
        #expect(ctrl.lastError == nil)
        #expect(box.registrations.count == 1)
        #expect(box.registrations.first?.shortcut == Self.cmdOptionK)
    }

    @Test func invalidNoModifiersIsRejectedWithoutTouchingRegistrar() {
        let box = RegistrarBox()
        let ctrl = box.makeController()

        let result = ctrl.apply(Self.noModifiers)

        #expect(result == false)
        #expect(ctrl.lastError != nil)
        #expect(box.registrations.isEmpty, "registrar must not be called for invalid shortcut")
        #expect(box.unregistrations.isEmpty)
    }

    @Test func emptyLabelIsRejectedWithoutTouchingRegistrar() {
        let box = RegistrarBox()
        let ctrl = box.makeController()

        let result = ctrl.apply(Self.emptyLabel)

        #expect(result == false)
        #expect(ctrl.lastError != nil)
        #expect(box.registrations.isEmpty)
    }

    @Test func functionOnlyModifierIsRejectedWithoutTouchingRegistrar() {
        let box = RegistrarBox()
        let ctrl = box.makeController()

        let result = ctrl.apply(Self.functionOnly)

        #expect(result == false)
        #expect(ctrl.lastError != nil)
        #expect(box.registrations.isEmpty)
    }

    @Test func registrationFailureReRegistersPreviousAndSetsLastErrorToNewShortcut() throws {
        let box = RegistrarBox()
        let ctrl = box.makeController()

        // Register first shortcut successfully
        #expect(ctrl.apply(Self.cmdOptionK) == true)
        #expect(ctrl.current == Self.cmdOptionK)
        let firstID = try #require(box.registrations.last?.id)

        // Now make registration fail only for cmdOptionP (old shortcut can re-register)
        box.failShortcut = Self.cmdOptionP
        let result = ctrl.apply(Self.cmdOptionP)

        #expect(result == false)
        // current must remain the previous shortcut (re-registration falls back)
        #expect(ctrl.current == Self.cmdOptionK)
        // lastError must name the NEW (failed) shortcut
        let errorText = try #require(ctrl.lastError)
        #expect(errorText.contains(Self.cmdOptionP.displayString))
        // The old ID was unregistered when we tried to swap
        #expect(box.unregistrations.contains(firstID))
        // The previous shortcut (cmdOptionK) must have been re-registered after the failure
        let reregistrations = box.registrations.filter { $0.shortcut == Self.cmdOptionK }
        #expect(reregistrations.count >= 2, "cmdOptionK should have been registered initially AND re-registered after rollback")
    }

    @Test func replacingShortcutUnregistersOldOneExactlyOnce() throws {
        let box = RegistrarBox()
        let ctrl = box.makeController()

        ctrl.apply(Self.cmdOptionK)
        let firstID = try #require(box.registrations.last?.id)

        ctrl.apply(Self.cmdOptionP)

        let timesUnregisteredFirst = box.unregistrations.filter { $0 == firstID }.count
        #expect(timesUnregisteredFirst == 1)
        #expect(ctrl.current == Self.cmdOptionP)
    }

    @Test func applyReturnsTrueForNilShortcut() throws {
        let box = RegistrarBox()
        let ctrl = box.makeController()

        ctrl.apply(Self.cmdOptionK)
        let firstID = try #require(box.registrations.last?.id)
        let result = ctrl.apply(nil)

        #expect(result == true)
        #expect(ctrl.current == nil)
        #expect(ctrl.lastError == nil)
        // Unregistered the previous one
        #expect(box.unregistrations.contains(firstID))
    }

    @Test func applyingSameShortcutTwiceDoesNotReRegister() {
        let box = RegistrarBox()
        let ctrl = box.makeController()

        ctrl.apply(Self.cmdOptionK)
        let registrationsAfterFirst = box.registrations.count

        ctrl.apply(Self.cmdOptionK)
        #expect(box.registrations.count == registrationsAfterFirst, "must not re-register same shortcut")
    }
}
