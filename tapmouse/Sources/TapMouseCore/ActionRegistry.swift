import Foundation

public final class ActionRegistry: @unchecked Sendable {
    public static let shared = ActionRegistry()

    /// `NSLock` thay cho dispatch-queue sync: đọc/ghi registry từ bất kỳ context nào (kể cả async
    /// context hoặc actor) mà không cần hop queue — nên không thể deadlock và không block executor.
    private let lock = NSLock()

    private var executables: [String: any ActionExecutable] = [:]
    private var _definitions: [ActionDefinition] = []
    private var definitionIndices: [String: Int] = [:]

    private init() {
        register(defaultKeyboardShortcutActions)
        register(defaultNavigationActions)
        register(defaultWindowManagementActions)
        register(defaultMediaActions)
        register(defaultSystemControlActions)
    }

    private func withLock<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body()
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
        withLock { registerInternal(executable) }
    }

    public func register(_ executables: [any ActionExecutable]) {
        withLock {
            for executable in executables {
                registerInternal(executable)
            }
        }
    }

    public var definitions: [ActionDefinition] {
        withLock { _definitions }
    }

    public func definition(for id: String) -> ActionDefinition? {
        withLock { executables[id]?.definition }
    }

    public func action(for id: String) -> (any ActionExecutable)? {
        withLock { executables[id] }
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
