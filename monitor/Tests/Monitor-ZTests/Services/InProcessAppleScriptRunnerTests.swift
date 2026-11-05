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
        let releaseGate = DispatchSemaphore(value: 0)

        await withTaskGroup(of: Void.self) { group in
            for _ in 0 ..< 8 {
                group.addTask {
                    _ = try? executor.execute {
                        counter.enter()
                        releaseGate.wait()
                        counter.leave()
                        return 1
                    }
                }
            }
            // For each of the 8 callers, verify it enters alone, then release it.
            for index in 0 ..< 8 {
                // totalCalls identifies WHICH caller is inside, so a previous caller that is still leaving cannot be
                // mistaken for the next one.
                let entered = await TestHelpers.eventually(timeout: 2.0) {
                    counter.totalCalls == index + 1 && counter.currentActive == 1
                }
                #expect(entered, "Caller must enter executor")
                #expect(counter.currentActive == 1)
                releaseGate.signal()
            }
        }

        #expect(counter.maxObserved <= 1)
        #expect(counter.totalCalls == 8)
    }

    @Test("Each caller receives its own result", .timeLimit(.minutes(1)))
    func eachCallerGetsOwnResult() async {
        let executor = AppleScriptSerialExecutor()

        let results = await withTaskGroup(of: (Int, String).self) { group in
            for i in 0 ..< 8 {
                let idx = i
                group.addTask {
                    let r = (try? executor.execute { "result-\(idx)" }) ?? ""
                    return (idx, r)
                }
            }
            var out: [(Int, String)] = []
            for await pair in group {
                out.append(pair)
            }
            return out
        }

        #expect(results.count == 8)
        // Every caller must receive exactly the script it submitted – no mix-ups.
        for (idx, result) in results {
            #expect(result == "result-\(idx)",
                    "Caller \(idx) expected \"result-\(idx)\" but got \"\(result)\"")
        }
        let unique = Set(results.map(\.1))
        #expect(unique.count == 8, "All 8 distinct results must appear")
    }
}

// MARK: - Helpers

private final class ConcurrencyCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var active = 0
    private(set) var maxObserved = 0
    private(set) var totalCalls = 0

    var currentActive: Int {
        lock.lock()
        defer { lock.unlock() }
        return active
    }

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
