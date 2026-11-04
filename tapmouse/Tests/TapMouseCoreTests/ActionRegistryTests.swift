import TapMouseCore
import XCTest

private struct MockActionExecutable: ActionExecutable {
    let definition: ActionDefinition

    func execute(with _: ActionContext) -> Bool {
        true
    }
}

final class ActionRegistryTests: XCTestCase {
    func testReRegisterReplacesDefinitionInRegistry() {
        let registry = ActionRegistry.shared

        let initialDef = ActionDefinition(
            id: "test_action_reregister",
            name: "Initial Name",
            category: .system,
            kind: .systemControl
        )
        registry.register(MockActionExecutable(definition: initialDef))

        let fetchedInitial = registry.definition(for: "test_action_reregister")
        XCTAssertEqual(fetchedInitial?.name, "Initial Name")

        let updatedDef = ActionDefinition(
            id: "test_action_reregister",
            name: "Updated Name",
            category: .system,
            kind: .systemControl
        )
        registry.register(MockActionExecutable(definition: updatedDef))

        let fetchedUpdated = registry.definition(for: "test_action_reregister")
        XCTAssertEqual(fetchedUpdated?.name, "Updated Name")

        let foundInDefinitions = registry.definitions.first(where: { $0.id == "test_action_reregister" })
        XCTAssertEqual(foundInDefinitions?.name, "Updated Name")
    }

    func testRegistrationOrderOfDefinitionsIsStable() {
        let registry = ActionRegistry.shared

        let actionA = MockActionExecutable(definition: ActionDefinition(
            id: "order_test_action_a",
            name: "Action A",
            category: .system,
            kind: .systemControl
        ))
        let actionB = MockActionExecutable(definition: ActionDefinition(
            id: "order_test_action_b",
            name: "Action B",
            category: .system,
            kind: .systemControl
        ))
        let actionC = MockActionExecutable(definition: ActionDefinition(
            id: "order_test_action_c",
            name: "Action C",
            category: .system,
            kind: .systemControl
        ))

        registry.register([actionA, actionB, actionC])

        let defsBefore = registry.definitions.map(\.id)
        guard let indexA = defsBefore.firstIndex(of: "order_test_action_a"),
              let indexB = defsBefore.firstIndex(of: "order_test_action_b"),
              let indexC = defsBefore.firstIndex(of: "order_test_action_c")
        else {
            XCTFail("Registered actions should be present in definitions")
            return
        }

        XCTAssertLessThan(indexA, indexB)
        XCTAssertLessThan(indexB, indexC)

        // Re-register B with modified definition
        let updatedB = MockActionExecutable(definition: ActionDefinition(
            id: "order_test_action_b",
            name: "Action B Modified",
            category: .system,
            kind: .systemControl
        ))
        registry.register(updatedB)

        let defsAfter = registry.definitions.map(\.id)
        let newIndexA = defsAfter.firstIndex(of: "order_test_action_a")
        let newIndexB = defsAfter.firstIndex(of: "order_test_action_b")
        let newIndexC = defsAfter.firstIndex(of: "order_test_action_c")

        XCTAssertEqual(newIndexA, indexA)
        XCTAssertEqual(newIndexB, indexB)
        XCTAssertEqual(newIndexC, indexC)
    }
}
