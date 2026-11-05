import Foundation

final class MockAppleScriptRunner: AppleScriptRunning, @unchecked Sendable {
    var stubbedResult: Result<String, Error> = .success("")
    private let lock = NSLock()
    private var _invokedScripts: [String] = []

    var invokedScripts: [String] {
        lock.lock()
        defer { lock.unlock() }
        return _invokedScripts
    }

    func run(script: String) throws -> String {
        lock.lock()
        _invokedScripts.append(script)
        lock.unlock()
        return try stubbedResult.get()
    }
}
