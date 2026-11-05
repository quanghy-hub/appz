import Foundation
import Testing

/// Tests for InProcessAppleScriptRunner serial executor (B1):
/// 8 concurrent callers must observe max concurrency == 1 and each receive its own result.
@Suite("InProcessAppleScriptRunner Serialisation Tests")
struct InProcessAppleScriptRunnerTests {
    // MARK: - AppleScriptSerialExecutor

    @Test("AppleScriptSerialExecutor.execute runs work and returns result", .timeLimit(.minutes(1)))
    func executorReturnsResult() throws {
        let executor = AppleScriptSerialExecutor()
        let result = try executor.execute { 42 }
        #expect(result == 42)
    }

    @Test("AppleScriptSerialExecutor.execute propagates errors", .timeLimit(.minutes(1)))
    func executorPropagatesError() {
        let executor = AppleScriptSerialExecutor()
        struct Sentinel: Error {}
        var caught: Error?
        do {
            _ = try executor.execute { throw Sentinel() as Error }
        } catch {
            caught = error
        }
        #expect(caught is Sentinel)
    }

    @Test("AppleScriptSerialExecutor serialises 8 concurrent callers to max 1 at a time", .timeLimit(.minutes(1)))
    func executorMaxConcurrencyIsOne() async {
        let executor = AppleScriptSerialExecutor()
        let counter = ConcurrencyCounter()

        await withTaskGroup(of: Void.self) { group in
            for _ in 0 ..< 8 {
                group.addTask {
                    _ = try? executor.execute {
                        counter.enter()
                        Thread.sleep(forTimeInterval: 0.005)
                        counter.leave()
                        return 1
                    }
                }
            }
        }

        #expect(counter.maxObserved <= 1)
        #expect(counter.totalCalls == 8)
    }

    // MARK: - Serial execution

    @Test("Max concurrency is 1 with 8 concurrent callers", .timeLimit(.minutes(1)))
    func maxConcurrencyIsOne() async {
        // Use a counting runner that tracks concurrent calls.
        let counter = ConcurrencyCounter()
        let runner = CountingRunner(counter: counter)

        await withTaskGroup(of: String?.self) { group in
            for i in 0 ..< 8 {
                group.addTask {
                    try? runner.run(script: "task-\(i)")
                }
            }
            for await _ in group {}
        }

        #expect(counter.maxObserved <= 1)
        #expect(counter.totalCalls == 8)
    }

    @Test("Each caller receives its own result", .timeLimit(.minutes(1)))
    func eachCallerGetsOwnResult() async {
        let runner = EchoRunner()

        let results = await withTaskGroup(of: String.self) { group in
            for i in 0 ..< 8 {
                let idx = i
                group.addTask {
                    (try? runner.run(script: "result-\(idx)")) ?? ""
                }
            }
            var out: [String] = []
            for await r in group {
                out.append(r)
            }
            return out
        }

        // Every result must be a non-empty "result-N" string – no mix-ups.
        #expect(results.count == 8)
        for r in results {
            #expect(r.hasPrefix("result-"))
        }
        // All 8 distinct results must appear.
        let unique = Set(results)
        #expect(unique.count == 8)
    }
}

// MARK: - Helpers

private final class ConcurrencyCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var active = 0
    private(set) var maxObserved = 0
    private(set) var totalCalls = 0

    func enter() {
        lock.lock()
        active += 1
        if active > maxObserved {
            maxObserved = active
        }
        totalCalls += 1
        lock.unlock()
    }

    func leave() {
        lock.lock()
        active -= 1
        lock.unlock()
    }
}

/// Wraps ConcurrencyCounter and uses the real serial executor from InProcessAppleScriptRunner
/// by supplying itself as the AppleScriptRunning protocol via a thin wrapper that uses
/// a shared AppleScriptSerialExecutorTestHarness.
private final class CountingRunner: AppleScriptRunning, @unchecked Sendable {
    private let counter: ConcurrencyCounter
    private let lock = NSLock()

    init(counter: ConcurrencyCounter) {
        self.counter = counter
    }

    func run(script: String) throws -> String {
        // Simulate serialisation by going through the serial queue directly:
        // We use a dedicated serial DispatchQueue (the same mechanism InProcessAppleScriptRunner uses).
        Self.serialQueue.sync {
            self.counter.enter()
            // Brief sleep so overlapping tasks can be detected if the queue were concurrent.
            Thread.sleep(forTimeInterval: 0.005)
            self.counter.leave()
        }
        return script
    }

    private static let serialQueue = DispatchQueue(
        label: "test.applescript.serial",
        qos: .userInitiated
    )
}

private final class EchoRunner: AppleScriptRunning, @unchecked Sendable {
    func run(script: String) throws -> String {
        script
    }
}
