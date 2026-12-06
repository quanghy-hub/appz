import AppKit
@testable import AppzHotKey
import Foundation
import Testing

/// Soak test: chạy `start()`/`stop()` 200 vòng cho recorder và event tap qua seam giả
/// (`FakeEventTapInstaller`) — không mở CGEvent tap thật — và khẳng định không rò rỉ handle/monitor,
/// `stop()` idempotent, cùng hành vi fallback HID → session → local monitor.
@Suite("AppzHotKey soak (recorder + event tap)")
struct AppzHotKeySoakTests {
    private static let soakCycles = 200

    private static func keyDown(keyCode: UInt16, flags: NSEvent.ModifierFlags, characters: String) -> NSEvent? {
        NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: flags,
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            characters: characters,
            charactersIgnoringModifiers: characters,
            isARepeat: false,
            keyCode: keyCode
        )
    }

    // MARK: - Recorder

    @Test("recorder start/stop 200 cycles leaks no tap handle and stop is idempotent")
    @MainActor
    func recorderStartStopSoak() {
        let installer = FakeEventTapInstaller()
        let recorder = AppzShortcutRecorder(installer: installer)

        for cycle in 0 ..< Self.soakCycles {
            recorder.startRecording()
            #expect(recorder.isRecording, "cycle \(cycle): recorder should be recording")
            #expect(recorder.activeModifiers.isEmpty, "cycle \(cycle): modifiers start empty")

            recorder.stopRecording(notify: false)
            // Idempotent: gọi lại nhiều lần không được tạo/gỡ thêm tài nguyên.
            recorder.stopRecording(notify: false)
            recorder.stopRecording()

            #expect(!recorder.isRecording, "cycle \(cycle): recorder should be stopped")
            #expect(installer.liveHandleCount == 0, "cycle \(cycle): leaked event tap handle")
            #expect(installer.liveMonitorCount == 0, "cycle \(cycle): leaked local monitor")
        }

        #expect(installer.hidAttempts == Self.soakCycles)
        #expect(installer.createdHandleCount == Self.soakCycles)
        #expect(installer.monitorsAdded == 0)
        // Mỗi handle đúng một lần disable + một lần invalidate: không double-release, không bỏ sót.
        #expect(installer.createdHandles.allSatisfy { $0.disableCount == 1 && $0.invalidateCount == 1 })
    }

    @Test("starting twice while recording does not create a second tap")
    @MainActor
    func repeatedStartIsIdempotent() {
        let installer = FakeEventTapInstaller()
        let recorder = AppzShortcutRecorder(installer: installer)

        recorder.startRecording()
        recorder.startRecording()
        recorder.startRecording()

        #expect(installer.createdHandleCount == 1)
        #expect(recorder.isRecording)

        recorder.stopRecording(notify: false)
        #expect(installer.liveHandleCount == 0)
        #expect(installer.createdHandleCount == 1)
    }

    // MARK: - Event tap

    @Test("event tap start/stop 200 cycles keeps mode consistent and releases every handle")
    @MainActor
    func eventTapStartStopSoak() {
        let installer = FakeEventTapInstaller()
        let tap = AppzHighPriorityEventTap(onEvent: { _, _, _, _ in false }, installer: installer)

        for cycle in 0 ..< Self.soakCycles {
            tap.start()
            #expect(tap.mode == .hidTap, "cycle \(cycle): expected HID tap mode")
            tap.stop()
            tap.stop() // idempotent
            #expect(tap.mode == .stopped, "cycle \(cycle): expected stopped")
            #expect(installer.liveHandleCount == 0, "cycle \(cycle): leaked handle after stop")
        }

        #expect(installer.hidAttempts == Self.soakCycles)
        #expect(installer.sessionAttempts == 0)
    }

    @Test("fallback to local monitor soak: 200 cycles add and remove exactly one monitor each")
    @MainActor
    func localMonitorFallbackSoak() {
        let installer = FakeEventTapInstaller(behaviour: .init(hidSucceeds: false, sessionSucceeds: false))
        let tap = AppzHighPriorityEventTap(onEvent: { _, _, _, _ in false }, installer: installer)

        for cycle in 0 ..< Self.soakCycles {
            tap.start()
            #expect(tap.mode == .localMonitorOnly, "cycle \(cycle): expected local monitor mode")
            #expect(installer.liveMonitorCount == 1, "cycle \(cycle): monitor not installed")
            tap.stop()
            #expect(installer.liveMonitorCount == 0, "cycle \(cycle): leaked local monitor")
            #expect(tap.mode == .stopped)
        }

        #expect(installer.hidAttempts == Self.soakCycles)
        #expect(installer.sessionAttempts == Self.soakCycles)
        #expect(installer.monitorsAdded == Self.soakCycles)
        #expect(installer.monitorsRemoved == Self.soakCycles)
    }

    @Test("session tap is used when the HID tap is refused")
    @MainActor
    func sessionTapFallback() {
        let installer = FakeEventTapInstaller(behaviour: .init(hidSucceeds: false))
        let tap = AppzHighPriorityEventTap(onEvent: { _, _, _, _ in false }, installer: installer)

        tap.start()
        #expect(tap.mode == .sessionTap)
        #expect(installer.hidAttempts == 1)
        #expect(installer.sessionAttempts == 1)
        #expect(installer.createdHandleCount == 1)

        tap.stop()
        #expect(installer.liveHandleCount == 0)
    }

    @Test("consumed event is swallowed, pass-through event is not")
    @MainActor
    func eventTapHandlerResultIsRespected() throws {
        let installer = FakeEventTapInstaller(behaviour: .init(hidSucceeds: false, sessionSucceeds: false))
        let tap = AppzHighPriorityEventTap(onEvent: { _, keyCode, _, _ in keyCode == 0 }, installer: installer)
        tap.start()

        let consumed = try #require(Self.keyDown(keyCode: 0, flags: [.command], characters: "a"))
        let passed = try #require(Self.keyDown(keyCode: 1, flags: [.command], characters: "s"))
        #expect(installer.deliverToMonitor(consumed))
        #expect(!installer.deliverToMonitor(passed))

        tap.stop()
        #expect(installer.liveMonitorCount == 0)
    }

    // MARK: - Recorder through the tap (monitor seam)

    @Test("recorder records through the fallback monitor and releases it")
    @MainActor
    func recorderRecordsThroughFallbackMonitor() throws {
        let installer = FakeEventTapInstaller(behaviour: .init(hidSucceeds: false, sessionSucceeds: false))
        let recorder = AppzShortcutRecorder(installer: installer)
        var delivered: [AppzShortcut?] = []

        recorder.startRecording { delivered.append($0) }
        #expect(installer.liveMonitorCount == 1)

        let event = try #require(Self.keyDown(keyCode: 0, flags: [.command], characters: "a"))
        #expect(installer.deliverToMonitor(event))
        let recorded = AppzShortcut(modifiers: [.command], keyCode: 0, keyLabel: "A")
        #expect(recorder.currentShortcut == recorded)
        #expect(!recorder.isRecording)
        #expect(installer.liveMonitorCount == 0)
        #expect(delivered.count == 1)
        #expect(delivered[0] == recorded)
    }

    @Test("recorder delete-to-clear emits nil and releases the tap")
    @MainActor
    func recorderDeleteClearsShortcut() throws {
        let installer = FakeEventTapInstaller(behaviour: .init(hidSucceeds: false, sessionSucceeds: false))
        let recorder = AppzShortcutRecorder(
            initialShortcut: AppzShortcut(modifiers: [.command], keyCode: 0, keyLabel: "A"),
            installer: installer
        )
        var delivered: [AppzShortcut?] = []

        recorder.startRecording { delivered.append($0) }
        let delete = try #require(Self.keyDown(keyCode: 51, flags: [], characters: "\u{7F}"))
        #expect(installer.deliverToMonitor(delete))

        #expect(recorder.currentShortcut == nil)
        #expect(!recorder.isRecording)
        #expect(installer.liveMonitorCount == 0)
        #expect(delivered.count == 1)
        #expect(delivered[0] == nil)
    }

    // MARK: - Concurrency

    @Test("concurrent start/stop from many tasks leaves no live handle")
    func concurrentStartStopSoak() async {
        let installer = FakeEventTapInstaller()
        let tap = AppzHighPriorityEventTap(onEvent: { _, _, _, _ in false }, installer: installer)

        await withTaskGroup(of: Void.self) { group in
            for _ in 0 ..< 6 {
                group.addTask {
                    for _ in 0 ..< 20 {
                        tap.start()
                        _ = tap.mode
                        tap.stop()
                    }
                }
            }
        }

        tap.stop()
        #expect(tap.mode == .stopped)
        #expect(installer.liveHandleCount == 0)
        // Mỗi vòng start thắng race tạo đúng một handle; stop song song không được release hai lần.
        #expect(installer.createdHandles.allSatisfy { $0.disableCount == 1 && $0.invalidateCount == 1 })
    }

    /// `seek/SmartPasteController` gọi tap qua protocol `EventTapLifecycle` (không `@MainActor`) ở module khác:
    /// hợp đồng `start()` / `stop()` / `isSystemWide` phải vẫn gọi được từ luồng nền.
    @Test("non-MainActor lifecycle seam (shape used by seek) still works")
    func externalLifecycleSeamCompatibility() async {
        let installer = FakeEventTapInstaller()
        let tap = AppzHighPriorityEventTap(onEvent: { _, _, _, _ in false }, installer: installer)
        let lifecycle: any ExternalEventTapLifecycle = tap
        #expect(!lifecycle.isSystemWide)

        await Task.detached {
            tap.start()
            tap.stop()
        }.value

        #expect(tap.mode == .stopped)
        #expect(installer.liveHandleCount == 0)
    }
}

// MARK: - Seam shape used by apps

/// Bản sao tối thiểu của `EventTapLifecycle` trong `seek` — giữ test này để thay đổi API không làm
/// vỡ call site ngoài package (không cần build app trong gate của package).
private protocol ExternalEventTapLifecycle: AnyObject {
    func start()
    func stop()
    var isSystemWide: Bool { get }
}

extension AppzHighPriorityEventTap: ExternalEventTapLifecycle {
    var isSystemWide: Bool {
        mode == .hidTap || mode == .sessionTap
    }
}
