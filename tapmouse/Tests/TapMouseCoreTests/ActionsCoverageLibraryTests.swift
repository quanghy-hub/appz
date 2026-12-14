import AppzHotKey
import TapMouseCore
import XCTest

final class ActionsCoverageLibraryTests: XCTestCase {
    func testActionCategoryAndDefinitionDisplay() {
        for category in ActionCategory.allCases {
            XCTAssertEqual(category.id, category.rawValue)
        }

        let defWithoutShortcut = ActionDefinition(
            id: "test_no_sc",
            name: "Simple Action",
            category: .system,
            kind: .systemControl
        )
        XCTAssertEqual(defWithoutShortcut.displayString, "Simple Action")

        let sc = AppzShortcut.tapMouse(modifiers: [.command], keyCode: 8, keyLabel: "C")
        let defWithShortcut = ActionDefinition(
            id: "test_sc",
            name: "Copy Action",
            category: .common,
            defaultShortcut: sc
        )
        XCTAssertTrue(defWithShortcut.displayString.contains("Copy Action - "))
    }

    func testUserActionCodable() throws {
        let sc = AppzShortcut.tapMouse(modifiers: [.command, .shift], keyCode: 17, keyLabel: "T")
        let actions: [UserAction] = [
            .catalogAction(actionId: "copy"),
            .customShortcut(sc),
            .openApp(bundleIdentifier: "com.apple.Safari", displayName: "Safari"),
            .openURL("https://apple.com"),
            .shellCommand("echo test"),
            .noAction
        ]

        let encoder = JSONEncoder()
        let decoder = JSONDecoder()

        for action in actions {
            let data = try encoder.encode(action)
            let decoded = try decoder.decode(UserAction.self, from: data)
            XCTAssertEqual(decoded, action)
        }
    }

    func testUserActionExecutablePropertiesAndDisplay() {
        let sc = AppzShortcut.tapMouse(modifiers: [.command], keyCode: 9, keyLabel: "V")

        // isExecutable
        XCTAssertTrue(UserAction.catalogAction(actionId: "copy").isExecutable)
        XCTAssertTrue(UserAction.customShortcut(sc).isExecutable)
        XCTAssertTrue(UserAction.openApp(bundleIdentifier: "app", displayName: "App").isExecutable)
        XCTAssertTrue(UserAction.openURL("https://test.com").isExecutable)
        XCTAssertTrue(UserAction.shellCommand("ls -la").isExecutable)
        XCTAssertFalse(UserAction.shellCommand("   \n\t ").isExecutable)
        XCTAssertFalse(UserAction.noAction.isExecutable)

        // displayString
        XCTAssertEqual(UserAction.customShortcut(sc).displayString(), "Custom - \(sc.displayString)")
        XCTAssertEqual(UserAction.openApp(bundleIdentifier: "id", displayName: "Finder").displayString(), "Open App - Finder")
        XCTAssertEqual(UserAction.openURL("https://x.com").displayString(), "Open URL - https://x.com")
        XCTAssertEqual(UserAction.shellCommand("date").displayString(), "Run Script")
        XCTAssertEqual(UserAction.noAction.displayString(), "No Action")
        XCTAssertEqual(UserAction.catalogAction(actionId: "non_existent_id").displayString(), "non_existent_id")
        XCTAssertTrue(UserAction.catalogAction(actionId: "copy").displayString().contains("Copy"))

        // shortcut
        XCTAssertEqual(UserAction.customShortcut(sc).shortcut(), sc)
        XCTAssertEqual(UserAction.catalogAction(actionId: "copy").shortcut()?.keyLabel, "C")
        XCTAssertNil(UserAction.catalogAction(actionId: "non_existent_id").shortcut())
        XCTAssertNil(UserAction.openApp(bundleIdentifier: "id", displayName: "Finder").shortcut())
        XCTAssertNil(UserAction.openURL("https://x.com").shortcut())
        XCTAssertNil(UserAction.shellCommand("date").shortcut())
        XCTAssertNil(UserAction.noAction.shortcut())
    }

    func testActionRegistrySearchAndStaticLookups() {
        let registry = ActionRegistry.shared

        // Empty / whitespace search returns all definitions
        let allDefs = registry.definitions
        XCTAssertEqual(registry.search("").count, allDefs.count)
        XCTAssertEqual(registry.search("   \n ").count, allDefs.count)

        // Query by name, category, id
        let byName = registry.search("Copy")
        XCTAssertTrue(byName.contains(where: { $0.id == "copy" }))

        let byCategory = registry.search("Browser / Tabs")
        XCTAssertFalse(byCategory.isEmpty)

        let byId = registry.search("media_play_pause")
        XCTAssertTrue(byId.contains(where: { $0.id == "media_play_pause" }))

        // Static definition lookups
        XCTAssertEqual(ActionRegistry.definition(for: "copy")?.id, "copy")
        XCTAssertEqual(ActionRegistry.definition(for: "copy")?.id, "copy")
        XCTAssertEqual(ActionRegistry.definition(for: "copy")?.id, "copy")
        XCTAssertNil(ActionRegistry.definition(for: "nonexistent_action_xyz"))

        // Unknown action returns nil
        XCTAssertNil(registry.action(for: "nonexistent_action_xyz"))
    }
}
