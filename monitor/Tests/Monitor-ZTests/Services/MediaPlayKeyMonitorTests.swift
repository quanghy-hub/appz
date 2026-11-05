import AppKit
import Testing

// MARK: - Fake NSEvent monitoring

/// A fake for NSEventMonitoring that records all calls
/// and exposes captured handlers for direct invocation.
/// Declared as @unchecked Sendable so it can be held by @MainActor tests.
final class FakeNSEventMonitoring: NSEventMonitoring, @unchecked Sendable {
    /// Opaque token used as return value for a monitor install.
    final class Token: @unchecked Sendable {}

    // Per-install stubbable return: set to nil to simulate install failure.
    var nextGlobalToken: AnyObject? = Token()
    var nextLocalToken: AnyObject? = Token()

    private(set) var addGlobalCallCount = 0
    private(set) var addLocalCallCount = 0
    private(set) var removeCallCount = 0
    private(set) var removedTokens: [AnyObject] = []

    private(set) var lastGlobalHandler: ((NSEvent) -> Void)?
    private(set) var lastLocalHandler: ((NSEvent) -> NSEvent?)?

    func addGlobalMonitor(
        matching _: NSEvent.EventTypeMask,
        handler: @escaping (NSEvent) -> Void
    ) -> AnyObject? {
        addGlobalCallCount += 1
        lastGlobalHandler = handler
        return nextGlobalToken
    }

    func addLocalMonitor(
        matching _: NSEvent.EventTypeMask,
        handler: @escaping (NSEvent) -> NSEvent?
    ) -> AnyObject? {
        addLocalCallCount += 1
        lastLocalHandler = handler
        return nextLocalToken
    }

    func removeMonitor(_ monitorObject: AnyObject) {
        removeCallCount += 1
        removedTokens.append(monitorObject)
    }
}

// MARK: - Helpers

/// Builds a data1 value as the monitor code constructs it.
private func makeData1(keyCode: Int, keyState: Int, isRepeat: Int) -> Int {
    (keyCode << 16) | (keyState << 8) | isRepeat
}

/// Creates a systemDefined NSEvent with the given data1 value, or returns nil on failure.
private func makeSystemDefinedEvent(data1: Int) -> NSEvent? {
    NSEvent.otherEvent(
        with: .systemDefined,
        location: .zero,
        modifierFlags: [],
        timestamp: 0,
        windowNumber: 0,
        context: nil,
        subtype: 8,
        data1: data1,
        data2: 0
    )
}

// MARK: - isInitialPlayPress pure-logic tests

@Suite("MediaPlayKeyMonitor.isInitialPlayPress Tests")
@MainActor
struct PlayKeyMonitorLogicTests {
    // NX_KEYTYPE_PLAY == 16

    @Test("Valid play key-down (not repeat) returns true")
    func validPlayPress() {
        let data1 = makeData1(keyCode: 16, keyState: 0xA, isRepeat: 0)
        #expect(MediaPlayKeyMonitor.isInitialPlayPress(data1: data1) == true)
    }

    @Test("Key-up state 0xB returns false")
    func playKeyUpStateBReturnsFalse() {
        let data1 = makeData1(keyCode: 16, keyState: 0xB, isRepeat: 0)
        #expect(MediaPlayKeyMonitor.isInitialPlayPress(data1: data1) == false)
    }

    @Test("Key-up state 0x0 returns false")
    func keyUpZeroState() {
        let data1 = makeData1(keyCode: 16, keyState: 0x0, isRepeat: 0)
        #expect(MediaPlayKeyMonitor.isInitialPlayPress(data1: data1) == false)
    }

    @Test("Repeat press returns false")
    func repeatPress() {
        let data1 = makeData1(keyCode: 16, keyState: 0xA, isRepeat: 1)
        #expect(MediaPlayKeyMonitor.isInitialPlayPress(data1: data1) == false)
    }

    @Test("Wrong key code 17 returns false")
    func wrongKeyCode17() {
        let data1 = makeData1(keyCode: 17, keyState: 0xA, isRepeat: 0)
        #expect(MediaPlayKeyMonitor.isInitialPlayPress(data1: data1) == false)
    }

    @Test("Key code 0 returns false")
    func zeroKeyCode() {
        let data1 = makeData1(keyCode: 0, keyState: 0xA, isRepeat: 0)
        #expect(MediaPlayKeyMonitor.isInitialPlayPress(data1: data1) == false)
    }

    @Test("Key code 20 returns false")
    func keyCode20() {
        let data1 = makeData1(keyCode: 20, keyState: 0xA, isRepeat: 0)
        #expect(MediaPlayKeyMonitor.isInitialPlayPress(data1: data1) == false)
    }

    @Test("data1 of zero returns false")
    func zeroData1() {
        #expect(MediaPlayKeyMonitor.isInitialPlayPress(data1: 0) == false)
    }

    @Test("Repeat with correct key/state still returns false")
    func repeatWithCorrectKeyStateReturnsFalse() {
        let data1 = makeData1(keyCode: 16, keyState: 0xA, isRepeat: 1)
        #expect(MediaPlayKeyMonitor.isInitialPlayPress(data1: data1) == false)
    }
}

// MARK: - Monitor lifecycle tests

@Suite("MediaPlayKeyMonitor Lifecycle Tests")
@MainActor
struct MediaPlayKeyMonitorLifecycleTests {
    // MARK: - start() / stop()

    @Test("start() installs both global and local monitors and returns true")
    func startInstallsBothMonitors() {
        let fake = FakeNSEventMonitoring()
        let monitor = MediaPlayKeyMonitor(eventMonitoring: fake)
        let result = monitor.start()
        #expect(result == true)
        #expect(fake.addGlobalCallCount == 1)
        #expect(fake.addLocalCallCount == 1)
    }

    @Test("start() returns false when global monitor install fails")
    func startReturnsFalseWhenGlobalFails() {
        let fake = FakeNSEventMonitoring()
        fake.nextGlobalToken = nil
        let monitor = MediaPlayKeyMonitor(eventMonitoring: fake)
        let result = monitor.start()
        #expect(result == false)
        // Global failed (nil) so the guard fires; rollback calls stop().
        // localMonitor was assigned before the guard check, so stop() removes it.
        #expect(fake.removeCallCount == 1, "Local monitor must be removed in rollback when global returns nil")
    }

    @Test("start() returns false when local monitor install fails")
    func startReturnsFalseWhenLocalFails() {
        let fake = FakeNSEventMonitoring()
        fake.nextLocalToken = nil
        let monitor = MediaPlayKeyMonitor(eventMonitoring: fake)
        let result = monitor.start()
        #expect(result == false)
        // Local failed (nil); global was non-nil so stop() removes it.
        #expect(fake.removeCallCount == 1, "Global monitor must be removed in rollback when local returns nil")
    }

    @Test("start() twice does not install a second pair of monitors")
    func startTwiceNoLeak() {
        let fake = FakeNSEventMonitoring()
        let monitor = MediaPlayKeyMonitor(eventMonitoring: fake)
        _ = monitor.start()
        _ = monitor.start()
        #expect(fake.addGlobalCallCount == 1, "Global monitor must be installed only once")
        #expect(fake.addLocalCallCount == 1, "Local monitor must be installed only once")
    }

    @Test("stop() removes both monitors exactly once")
    func stopRemovesBothMonitors() {
        let fake = FakeNSEventMonitoring()
        let monitor = MediaPlayKeyMonitor(eventMonitoring: fake)
        _ = monitor.start()
        monitor.stop()
        #expect(fake.removeCallCount == 2, "Both global and local monitors must be removed")
    }

    @Test("stop() is idempotent: second call does not remove again")
    func stopIsIdempotent() {
        let fake = FakeNSEventMonitoring()
        let monitor = MediaPlayKeyMonitor(eventMonitoring: fake)
        _ = monitor.start()
        monitor.stop()
        monitor.stop()
        #expect(fake.removeCallCount == 2, "stop() twice must not remove more than 2 times total")
    }

    @Test("stop() before start() does nothing")
    func stopBeforeStart() {
        let fake = FakeNSEventMonitoring()
        let monitor = MediaPlayKeyMonitor(eventMonitoring: fake)
        monitor.stop()
        #expect(fake.removeCallCount == 0)
    }

    @Test("start() after stop() reinstalls monitors")
    func startAfterStop() {
        let fake = FakeNSEventMonitoring()
        let monitor = MediaPlayKeyMonitor(eventMonitoring: fake)
        _ = monitor.start()
        monitor.stop()
        // Fresh tokens for the second install
        fake.nextGlobalToken = FakeNSEventMonitoring.Token()
        fake.nextLocalToken = FakeNSEventMonitoring.Token()
        let result = monitor.start()
        #expect(result == true)
        #expect(fake.addGlobalCallCount == 2)
        #expect(fake.addLocalCallCount == 2)
    }

    // MARK: - Callback fires onPlayPressed via local handler

    @Test("Local handler fires onPlayPressed for valid play event")
    func localHandlerFiresOnPlayPressedForValidData1() throws {
        let fake = FakeNSEventMonitoring()
        let monitor = MediaPlayKeyMonitor(eventMonitoring: fake)
        var callCount = 0
        monitor.onPlayPressed = { callCount += 1 }
        _ = monitor.start()

        let validData1 = makeData1(keyCode: 16, keyState: 0xA, isRepeat: 0)
        let event = try #require(
            makeSystemDefinedEvent(data1: validData1),
            "NSEvent construction must succeed for play key-down"
        )
        _ = fake.lastLocalHandler?(event)
        #expect(callCount == 1, "onPlayPressed must fire for a valid play event")
    }

    @Test("Local handler does not fire onPlayPressed for wrong key code")
    func localHandlerDoesNotFireForWrongKeyCode() throws {
        let fake = FakeNSEventMonitoring()
        let monitor = MediaPlayKeyMonitor(eventMonitoring: fake)
        var callCount = 0
        monitor.onPlayPressed = { callCount += 1 }
        _ = monitor.start()

        let wrongData1 = makeData1(keyCode: 17, keyState: 0xA, isRepeat: 0)
        let event = try #require(
            makeSystemDefinedEvent(data1: wrongData1),
            "NSEvent construction must succeed for wrong key code"
        )
        _ = fake.lastLocalHandler?(event)
        #expect(callCount == 0, "onPlayPressed must NOT fire for wrong key code")
    }

    @Test("Local handler does not fire onPlayPressed for repeat press")
    func localHandlerDoesNotFireForRepeat() throws {
        let fake = FakeNSEventMonitoring()
        let monitor = MediaPlayKeyMonitor(eventMonitoring: fake)
        var callCount = 0
        monitor.onPlayPressed = { callCount += 1 }
        _ = monitor.start()

        let repeatData1 = makeData1(keyCode: 16, keyState: 0xA, isRepeat: 1)
        let event = try #require(
            makeSystemDefinedEvent(data1: repeatData1),
            "NSEvent construction must succeed for repeat press"
        )
        _ = fake.lastLocalHandler?(event)
        #expect(callCount == 0, "onPlayPressed must NOT fire for a repeat press")
    }

    @Test("Local handler does not fire onPlayPressed for key-up state")
    func localHandlerDoesNotFireForKeyUp() throws {
        let fake = FakeNSEventMonitoring()
        let monitor = MediaPlayKeyMonitor(eventMonitoring: fake)
        var callCount = 0
        monitor.onPlayPressed = { callCount += 1 }
        _ = monitor.start()

        let upData1 = makeData1(keyCode: 16, keyState: 0xB, isRepeat: 0)
        let event = try #require(
            makeSystemDefinedEvent(data1: upData1),
            "NSEvent construction must succeed for key-up state"
        )
        _ = fake.lastLocalHandler?(event)
        #expect(callCount == 0, "onPlayPressed must NOT fire for key-up state")
    }

    @Test("Local handler returns event unmodified")
    func localHandlerReturnsEventUnmodified() throws {
        let fake = FakeNSEventMonitoring()
        let monitor = MediaPlayKeyMonitor(eventMonitoring: fake)
        monitor.onPlayPressed = {}
        _ = monitor.start()

        let data1 = makeData1(keyCode: 16, keyState: 0xA, isRepeat: 0)
        let event = try #require(
            makeSystemDefinedEvent(data1: data1),
            "NSEvent construction must succeed"
        )
        let returned = fake.lastLocalHandler?(event)
        #expect(returned === event, "Local handler must return the event unmodified")
    }

    // MARK: - cleanup()

    @Test("cleanup() stops monitors and is safe to call without start")
    func cleanupWithoutStart() {
        let fake = FakeNSEventMonitoring()
        let monitor = MediaPlayKeyMonitor(eventMonitoring: fake)
        monitor.cleanup() // must not crash
        #expect(fake.removeCallCount == 0)
    }

    // MARK: - Global handler fires onPlayPressed via Task

    @Test("Global handler schedules onPlayPressed on main actor for valid play event")
    func globalHandlerSchedulesOnPlayPressed() async throws {
        let fake = FakeNSEventMonitoring()
        let monitor = MediaPlayKeyMonitor(eventMonitoring: fake)
        // Use a main-actor-isolated box to avoid Sendable capture issues.
        actor Counter { var value = 0
            func increment() {
                value += 1
            }
        }
        let counter = Counter()
        monitor.onPlayPressed = { Task { await counter.increment() } }
        _ = monitor.start()

        let validData1 = makeData1(keyCode: 16, keyState: 0xA, isRepeat: 0)
        let event = try #require(
            makeSystemDefinedEvent(data1: validData1),
            "NSEvent construction must succeed for valid play event"
        )
        fake.lastGlobalHandler?(event)

        // The global handler schedules Task { @MainActor in } so we yield.
        let fired = await TestHelpers.eventually {
            await counter.value > 0
        }
        #expect(fired, "onPlayPressed must be scheduled via global handler for a valid play event")
        #expect(await counter.value == 1)
    }

    @Test("Global handler does not schedule onPlayPressed for wrong key")
    func globalHandlerDoesNotScheduleForWrongKey() async throws {
        let fake = FakeNSEventMonitoring()
        let monitor = MediaPlayKeyMonitor(eventMonitoring: fake)
        actor Counter { var value = 0
            func increment() {
                value += 1
            }
        }
        let counter = Counter()
        monitor.onPlayPressed = { Task { await counter.increment() } }
        _ = monitor.start()

        let wrongData1 = makeData1(keyCode: 17, keyState: 0xA, isRepeat: 0)
        let event = try #require(
            makeSystemDefinedEvent(data1: wrongData1),
            "NSEvent construction must succeed for wrong key code"
        )
        fake.lastGlobalHandler?(event)

        // Brief yield; callback must NOT fire.
        for _ in 0 ..< 5 {
            await Task.yield()
        }
        #expect(await counter.value == 0, "onPlayPressed must NOT fire for wrong key code via global handler")
    }

    @Test("cleanup() stops active monitors")
    func cleanupAfterStart() {
        let fake = FakeNSEventMonitoring()
        let monitor = MediaPlayKeyMonitor(eventMonitoring: fake)
        _ = monitor.start()
        monitor.cleanup()
        #expect(fake.removeCallCount == 2, "cleanup() must remove both monitors")
    }

    @Test("cleanup() is idempotent")
    func cleanupIsIdempotent() {
        let fake = FakeNSEventMonitoring()
        let monitor = MediaPlayKeyMonitor(eventMonitoring: fake)
        _ = monitor.start()
        monitor.cleanup()
        monitor.cleanup()
        #expect(fake.removeCallCount == 2, "cleanup() twice must not remove more than 2 times")
    }

    // MARK: - PlayKeyMonitoring protocol conformance

    @Test("MediaPlayKeyMonitor conforms to PlayKeyMonitoring")
    func conformsToProtocol() {
        let fake = FakeNSEventMonitoring()
        let monitor: PlayKeyMonitoring = MediaPlayKeyMonitor(eventMonitoring: fake)
        #expect(monitor.onPlayPressed == nil)
    }
}
