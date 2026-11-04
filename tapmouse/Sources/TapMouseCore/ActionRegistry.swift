import Foundation

public final class ActionRegistry: @unchecked Sendable {
    public static let shared = ActionRegistry()

    private var executables: [String: any ActionExecutable] = [:]
    private var _definitions: [ActionDefinition] = []
    private var definitionIndices: [String: Int] = [:]
    private let queue = DispatchQueue(label: "com.tapmouse.ActionRegistry", attributes: .concurrent)

    private init() {
        register(defaultKeyboardShortcutActions)
        register(defaultNavigationActions)
        register(defaultWindowManagementActions)
        register(defaultMediaActions)
        register(defaultSystemControlActions)
    }

    private func registerInternal(_ executable: any ActionExecutable) {
        let id = executable.definition.id
        executables[id] = executable

        if let index = definitionIndices[id] {
            _definitions[index] = executable.definition
        } else {
            definitionIndices[id] = _definitions.count
            _definitions.append(executable.definition)
        }
    }

    public func register(_ executable: any ActionExecutable) {
        queue.async(flags: .barrier) {
            self.registerInternal(executable)
        }
    }

    public func register(_ executables: [any ActionExecutable]) {
        queue.async(flags: .barrier) {
            for executable in executables {
                self.registerInternal(executable)
            }
        }
    }

    public var definitions: [ActionDefinition] {
        queue.sync { _definitions }
    }

    public func definition(for id: String) -> ActionDefinition? {
        queue.sync { executables[id]?.definition }
    }

    public func action(for id: String) -> (any ActionExecutable)? {
        queue.sync { executables[id] }
    }

    public func search(_ query: String) -> [ActionDefinition] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let allDefs = definitions
        guard !trimmed.isEmpty else {
            return allDefs
        }
        return allDefs.filter {
            $0.name.localizedCaseInsensitiveContains(trimmed)
                || $0.category.rawValue.localizedCaseInsensitiveContains(trimmed)
                || $0.id.localizedCaseInsensitiveContains(trimmed)
        }
    }

    public static func definition(id: String) -> ActionDefinition? {
        shared.definition(for: id)
    }

    public static func definition(_ id: String) -> ActionDefinition? {
        shared.definition(for: id)
    }

    public static func definition(for id: String) -> ActionDefinition? {
        shared.definition(for: id)
    }
}

public protocol ActionExecutable: Sendable {
    var definition: ActionDefinition { get }
    func execute(with context: ActionContext) -> Bool
}
