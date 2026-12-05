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

    /// Registry dùng lock thay cho `queue.sync`: đăng ký + đọc từ >100 task song song phải an toàn
    /// (không race/crash) và mỗi action phải đọc lại được ngay sau khi đăng ký.
    func testConcurrentRegistrationAndLookupIsThreadSafe() async {
        let registry = ActionRegistry.shared
        let iterations = 128

        await withTaskGroup(of: Void.self) { group in
            for index in 0 ..< iterations {
                group.addTask {
                    let id = "concurrent_action_\(index)"
                    let executable = MockActionExecutable(definition: ActionDefinition(
                        id: id,
                        name: "Concurrent \(index)",
                        category: .system,
                        kind: .systemControl
                    ))
                    registry.register(executable)

                    XCTAssertEqual(registry.definition(for: id)?.name, "Concurrent \(index)")
                    XCTAssertNotNil(registry.action(for: id))
                    XCTAssertTrue(registry.definitions.contains { $0.id == id })
                    XCTAssertTrue(registry.search("Concurrent").contains { $0.id == id })
                }
            }
        }

        for index in 0 ..< iterations {
            let id = "concurrent_action_\(index)"
            XCTAssertEqual(registry.definition(for: id)?.name, "Concurrent \(index)")
            XCTAssertNotNil(registry.action(for: id))
        }
        XCTAssertFalse(registry.definitions.isEmpty)
    }

    /// Ghi đè liên tục cùng một id từ nhiều task: luôn còn đúng một definition cho id đó trong
    /// `definitions` (không sinh phần tử trùng) và registry vẫn đọc được ở giữa các lần ghi.
    func testConcurrentReRegisterOfSameIDKeepsSingleDefinition() async {
        let registry = ActionRegistry.shared
        let id = "concurrent_single_definition"

        await withTaskGroup(of: Void.self) { group in
            for index in 0 ..< 100 {
                group.addTask {
                    registry.register(MockActionExecutable(definition: ActionDefinition(
                        id: id,
                        name: "Version \(index)",
                        category: .system,
                        kind: .systemControl
                    )))
                    XCTAssertNotNil(registry.definition(for: id))
                }
            }
        }

        XCTAssertEqual(registry.definitions.filter { $0.id == id }.count, 1)
        XCTAssertFalse(registry.definitions.contains { $0.id == id && $0.name.isEmpty })
    }
}
