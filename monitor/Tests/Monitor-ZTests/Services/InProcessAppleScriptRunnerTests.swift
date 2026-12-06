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
                        // Hold the slot briefly so overlapping callers would be observed if serialisation broke.
                        Thread.sleep(forTimeInterval: 0.02)
                        counter.leave()
                        return 1
                    }
                }
            }
        }

        #expect(counter.maxObserved == 1, "Serial executor must never run two scripts at once")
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

// MARK: - Async execution (cancellation / timeout)

extension InProcessAppleScriptRunnerTests {
    @Test("executeAsync times out instead of blocking forever", .timeLimit(.minutes(1)))
    func executeAsyncTimeout() async {
        let executor = AppleScriptSerialExecutor()
        do {
            _ = try await executor.executeAsync(timeout: 0.05) { () -> Int in
                Thread.sleep(forTimeInterval: 1.0)
                return 1
            }
            Issue.record("A hung script must time out")
        } catch {
            let error = error as NSError
            #expect(error.domain == "AppleScriptSerialExecutor")
            #expect(error.code == -1)
            #expect(error.localizedDescription.contains("timed out"))
        }
    }

    @Test("executeAsync drops queued work cancelled before it starts", .timeLimit(.minutes(1)))
    func executeAsyncCancellationSkipsQueuedWork() async {
        let executor = AppleScriptSerialExecutor()
        let ran = RanFlag()

        // Hold the serial queue so the cancellable job is definitely still queued.
        let blockerStarted = RanFlag()
        let blocker = Task {
            try? await executor.executeAsync { () -> Int in
                blockerStarted.set()
                Thread.sleep(forTimeInterval: 0.3)
                return 0
            }
        }
        let started = await TestHelpers.eventually(timeout: 5.0) { blockerStarted.value }
        #expect(started, "Blocker must occupy the serial queue")
        let cancellable = Task { () -> Bool in
            do {
                _ = try await executor.executeAsync { () -> Int in
                    ran.set()
                    return 1
                }
                return true
            } catch is CancellationError {
                return false
            } catch {
                return false
            }
        }
        cancellable.cancel()

        _ = await blocker.value
        let completed = await cancellable.value
        #expect(!completed, "Cancelled execution must resolve with CancellationError")
        #expect(!ran.value, "Queued work cancelled before it starts must not run")
    }
}

private final class RanFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var _value = false

    var value: Bool {
        lock.lock()
        defer { lock.unlock() }
        return _value
    }

    func set() {
        lock.lock()
        _value = true
        lock.unlock()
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
