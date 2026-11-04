import TapMouseCore
import XCTest

final class ActionsCoverageSystemShortcutTests: XCTestCase {
    func testAppleScriptActionBranches() {
        let context = RecordingActionContext()

        // 1. Script execution
        let scriptAct = AppleScriptAction(
            id: "test_script",
            name: "Test Script",
            category: .system,
            script: "say hello"
        )
        XCTAssertTrue(scriptAct.execute(with: context))
        XCTAssertEqual(context.appleScripts.count, 1)
        XCTAssertEqual(context.appleScripts.first?.script, "say hello")
        XCTAssertEqual(context.appleScripts.first?.label, "Test Script")

        // 2. System keystroke execution & computed defaultShortcut (keyCode 53 "Esc")
        let strokeAct = AppleScriptAction(
            id: "test_stroke",
            name: "Test Stroke",
            category: .system,
            systemKeystroke: (53, ["command down", "option down", "control down", "shift down"])
        )
        XCTAssertEqual(strokeAct.definition.defaultShortcut?.keyLabel, "Esc")
        XCTAssertEqual(strokeAct.definition.defaultShortcut?.keyCode, 53)
        XCTAssertTrue(strokeAct.execute(with: context))
        XCTAssertEqual(context.systemKeystrokes.count, 1)
        XCTAssertEqual(context.systemKeystrokes.first?.keyCode, 53)
        XCTAssertEqual(context.systemKeystrokes.first?.label, "Test Stroke")

        // 3. System keystroke with other key code label
        let strokeOther = AppleScriptAction(
            id: "test_stroke_other",
            name: "Other Stroke",
            category: .system,
            systemKeystroke: (49, ["command down"])
        )
        XCTAssertEqual(strokeOther.definition.defaultShortcut?.keyLabel, "49")

        // 4. Neither script nor systemKeystroke
        let emptyAct = AppleScriptAction(
            id: "test_empty",
            name: "Empty",
            category: .system
        )
        XCTAssertFalse(emptyAct.execute(with: context))
    }

    func testOpenSystemAppAndShellScriptActions() {
        let context = RecordingActionContext()

        let appAct = OpenSystemAppAction(
            id: "open_calc",
            name: "Calculator",
            category: .system,
            appPath: "/System/Applications/Calculator.app"
        )
        XCTAssertFalse(appAct.definition.requiresAccessibility)
        XCTAssertTrue(appAct.execute(with: context))
        XCTAssertEqual(context.systemApps.first?.path, "/System/Applications/Calculator.app")
        XCTAssertEqual(context.systemApps.first?.label, "Calculator")

        let shellAct = ShellScriptAction(
            id: "run_ls",
            name: "Run LS",
            category: .script,
            command: "ls -la"
        )
        XCTAssertFalse(shellAct.definition.requiresAccessibility)
        XCTAssertTrue(shellAct.execute(with: context))
        XCTAssertEqual(context.shellCommands, ["ls -la"])
    }

    func testDefaultSystemControlActionsExecute() {
        let context = RecordingActionContext()
        XCTAssertFalse(defaultSystemControlActions.isEmpty)
        for act in defaultSystemControlActions {
            XCTAssertTrue(act.execute(with: context))
        }
    }

    func testPredefinedShortcutActionAndDefaults() {
        let context = RecordingActionContext()
        let customPre = PredefinedShortcutAction(
            id: "custom_pre",
            name: "Custom Pre",
            category: .common,
            modifiers: [.command],
            keyCode: 1,
            keyLabel: "S"
        )
        XCTAssertTrue(customPre.definition.requiresAccessibility)
        XCTAssertTrue(customPre.execute(with: context))
        XCTAssertEqual(context.shortcuts.count, 1)

        // Execute all default keyboard shortcut actions
        context.shortcuts.removeAll()
        XCTAssertFalse(defaultKeyboardShortcutActions.isEmpty)
        for act in defaultKeyboardShortcutActions {
            XCTAssertTrue(act.execute(with: context))
        }
        XCTAssertEqual(context.shortcuts.count, defaultKeyboardShortcutActions.count)
    }
}
