import AppzHotKey
import TapMouseCore
import XCTest

final class RecordingActionContext: ActionContext {
    var logs: [String] = []
    var shortcuts: [AppzShortcut] = []
    var clickedButtons: [String] = []
    var clickButtonResult: Bool = true
    var windowArrangements: [WindowArrangement] = []
    var scrolls: [(direction: Int32, label: String)] = []
    var mediaKeys: [Int32] = []
    var appleScripts: [(script: String, label: String)] = []
    var systemKeystrokes: [(keyCode: Int, modifiers: [String], label: String)] = []
    var systemApps: [(path: String, label: String)] = []
    var openedURLs: [String] = []
    var openedApps: [String] = []
    var shellCommands: [String] = []

    func log(_ message: String) {
        logs.append(message)
    }

    func runShortcut(_ shortcut: AppzShortcut) {
        shortcuts.append(shortcut)
    }

    func clickFrontmostWindowButton(_ attribute: String) -> Bool {
        clickedButtons.append(attribute)
        return clickButtonResult
    }

    func arrangeFrontWindow(_ arrangement: WindowArrangement) {
        windowArrangements.append(arrangement)
    }

    func postHorizontalScroll(direction: Int32, label: String) {
        scrolls.append((direction, label))
    }

    func postMediaKey(_ key: Int32) {
        mediaKeys.append(key)
    }

    func runAppleScript(_ script: String, label: String) {
        appleScripts.append((script, label))
    }

    func runAppleScriptSystemKeystroke(keyCode: Int, modifiers: [String], label: String) {
        systemKeystrokes.append((keyCode, modifiers, label))
    }

    func openSystemApplication(path: String, label: String) {
        systemApps.append((path, label))
    }

    func openURL(_ string: String) {
        openedURLs.append(string)
    }

    func openApp(bundleIdentifier: String) {
        openedApps.append(bundleIdentifier)
    }

    func runShellCommand(_ command: String) {
        shellCommands.append(command)
    }
}

final class ActionsCoverageUserActionTests: XCTestCase {
    func testExecutableResolutionAndExecution() {
        let context = RecordingActionContext()

        // Custom shortcut
        let shortcut = AppzShortcut.tapMouse(modifiers: [.command, .shift], keyCode: 9, keyLabel: "V")
        guard let customExec = UserAction.customShortcut(shortcut).executable() else {
            XCTFail("Should resolve customShortcut executable")
            return
        }
        XCTAssertEqual(customExec.definition.id, "custom_shortcut_9")
        XCTAssertEqual(customExec.definition.category, .common)
        XCTAssertEqual(customExec.definition.kind, .shortcut)
        XCTAssertTrue(customExec.definition.requiresAccessibility)
        XCTAssertTrue(customExec.execute(with: context))
        XCTAssertEqual(context.shortcuts, [shortcut])

        // Open app
        guard let openAppExec = UserAction.openApp(bundleIdentifier: "com.apple.Safari", displayName: "Safari").executable() else {
            XCTFail("Should resolve openApp executable")
            return
        }
        XCTAssertEqual(openAppExec.definition.id, "open_app_com.apple.Safari")
        XCTAssertEqual(openAppExec.definition.name, "Open Safari")
        XCTAssertEqual(openAppExec.definition.category, .app)
        XCTAssertEqual(openAppExec.definition.kind, .openApp)
        XCTAssertFalse(openAppExec.definition.requiresAccessibility)
        XCTAssertTrue(openAppExec.execute(with: context))
        XCTAssertEqual(context.openedApps, ["com.apple.Safari"])

        // Open URL
        guard let openURLExec = UserAction.openURL("https://example.com").executable() else {
            XCTFail("Should resolve openURL executable")
            return
        }
        XCTAssertEqual(openURLExec.definition.id, "open_url")
        XCTAssertEqual(openURLExec.definition.category, .app)
        XCTAssertEqual(openURLExec.definition.kind, .openURL)
        XCTAssertFalse(openURLExec.definition.requiresAccessibility)
        XCTAssertTrue(openURLExec.execute(with: context))
        XCTAssertEqual(context.openedURLs, ["https://example.com"])

        // Shell command
        guard let shellExec = UserAction.shellCommand("echo hi").executable() else {
            XCTFail("Should resolve shellCommand executable")
            return
        }
        XCTAssertEqual(shellExec.definition.id, "shell_command")
        XCTAssertEqual(shellExec.definition.category, .script)
        XCTAssertEqual(shellExec.definition.kind, .shellCommand)
        XCTAssertFalse(shellExec.definition.requiresAccessibility)
        XCTAssertTrue(shellExec.execute(with: context))
        XCTAssertEqual(context.shellCommands, ["echo hi"])

        // No action
        guard let noActionExec = UserAction.noAction.executable() else {
            XCTFail("Should resolve noAction executable")
            return
        }
        XCTAssertEqual(noActionExec.definition.id, "no_action")
        XCTAssertEqual(noActionExec.definition.kind, .noAction)
        XCTAssertTrue(noActionExec.execute(with: context))

        // Catalog action known & unknown
        XCTAssertNotNil(UserAction.catalogAction(actionId: "copy").executable())
        XCTAssertNil(UserAction.catalogAction(actionId: "non_existent_action_xyz").executable())
    }
}
