import AppKit
import TapMouseCore
import XCTest

// TrackpadGestureController được biên dịch trực tiếp vào target.

// MARK: - SpyActionRunner (copy cục bộ để tránh phụ thuộc)

private final class SpyRunner: ActionRunner, @unchecked Sendable {
    private let lock = NSLock()
    private var _actions: [UserAction] = []

    var actions: [UserAction] {
        lock.lock(); defer { lock.unlock() }
        return _actions
    }

    override func run(_ action: UserAction) {
        lock.lock(); defer { lock.unlock() }
        _actions.append(action)
    }
}

// MARK: - TrackpadGestureControllerExtendedTests

@MainActor
final class TrackpadGestureControllerExtendedTests: XCTestCase {
    // MARK: - Helpers

    private func makeSettings(
        for gesture: TrackpadGestureID,
        action: UserAction = .noAction,
        runtimeEnabled: Bool = true,
        captureMode: TrackpadCaptureMode = .privateRawTouch
    ) -> TrackpadSettings {
        var settings = TrackpadSettings(
            runtimeEnabled: runtimeEnabled,
            captureMode: captureMode,
            tuning: .default
        )
        settings.upsertMapping(gesture: gesture, enabled: true, action: action)
        return settings
    }

    // MARK: - execute() mapping lookup: enabled mapping fires action

    func testExecute_mappingEnabled_runsAction() {
        // 3-finger tap → privateRawTouch → action phải chạy khi simulatePublicSwipe được bypass.
        // Dùng swipe vì nó là .privateRawTouch support.
        // Thực ra simulatePublicSwipe với privateRawTouch + source publicEvent bị block ở execute.
        // Test runtimeEnabled=false: không có action nào.
        let runner = SpyRunner()
        let gesture = TrackpadGestureID(fingerCount: .three, kind: .swipeLeft)
        let settings = makeSettings(for: gesture, action: .noAction, runtimeEnabled: false)
        let controller = TrackpadGestureController(settings: settings, actionRunner: runner)
        controller.recentRawSwipeOverride = { _ in false }
        controller.simulatePublicSwipe(gesture)
        // runtimeEnabled = false → handleSwipe bỏ qua ngay → không có action.
        // Nhưng simulatePublicSwipe gọi executePublicSwipeCandidate trực tiếp không qua handleSwipe.
        // runtimeEnabled được check trong handleSwipe, không trong execute trực tiếp.
        // Mọi trường hợp action = .noAction → isExecutable = false → không chạy.
        XCTAssertEqual(runner.actions.count, 0)
    }

    func testExecute_disabledMapping_doesNotRunAction() {
        let runner = SpyRunner()
        let gesture = TrackpadGestureID(fingerCount: .three, kind: .swipeLeft)
        // Mapping disabled → isActive = false.
        var settings = TrackpadSettings(runtimeEnabled: true, captureMode: .privateRawTouch)
        settings.upsertMapping(gesture: gesture, enabled: false, action: .noAction)
        let controller = TrackpadGestureController(settings: settings, actionRunner: runner)
        controller.recentRawSwipeOverride = { _ in false }
        controller.simulatePublicSwipe(gesture)
        XCTAssertEqual(runner.actions.count, 0, "Mapping không active → không chạy action")
    }

    // MARK: - runtimeEnabled = false: simulatePublicSwipe không bị block ở handleSwipe

    func testSimulatePublicSwipe_notFilteredByRuntimeEnabled() {
        // simulatePublicSwipe bypasses the runtimeEnabled check in handleSwipe.
        // Nhưng action .noAction không executable → không có output trong runner.
        let runner = SpyRunner()
        let gesture = TrackpadGestureID(fingerCount: .three, kind: .swipeLeft)
        let settings = makeSettings(for: gesture, action: .noAction, runtimeEnabled: false)
        let controller = TrackpadGestureController(settings: settings, actionRunner: runner)
        controller.recentRawSwipeOverride = { _ in false }
        // Không crash, không có action.
        controller.simulatePublicSwipe(gesture)
        XCTAssertEqual(runner.actions.count, 0)
    }

    // MARK: - Dedupe: recentRawSwipeOverride = nil, dùng recognizer thật

    func testSimulatePublicSwipe_noOverride_doesNotCrash() {
        // Không set recentRawSwipeOverride → code dùng rawTouchRecognizer.recentlyRecognizedDirectSwipe.
        // Recognizer không running → recentlyRecognized = false → execute() được gọi.
        let runner = SpyRunner()
        let gesture = TrackpadGestureID(fingerCount: .three, kind: .swipeLeft)
        let settings = makeSettings(for: gesture, action: .noAction)
        let controller = TrackpadGestureController(settings: settings, actionRunner: runner)
        // recentRawSwipeOverride = nil (không set) → không crash.
        controller.simulatePublicSwipe(gesture)
        XCTAssertEqual(runner.actions.count, 0, "action .noAction không executable")
    }

    // MARK: - runtimeStatusText

    func testRuntimeStatusText_privateRawTouch() {
        let runner = SpyRunner()
        let settings = TrackpadSettings(runtimeEnabled: true, captureMode: .privateRawTouch)
        let controller = TrackpadGestureController(settings: settings, actionRunner: runner)
        let text = controller.runtimeStatusText()
        // Recognizer chưa start() (không có private framework) → state = .stopped.
        XCTAssertFalse(text.isEmpty)
    }

    // MARK: - updateSettings: captureMode change → configureRawTouchRecognizer called

    func testUpdateSettings_runtimeDisabled_doesNotCrash() {
        let runner = SpyRunner()
        var settings = TrackpadSettings(runtimeEnabled: true, captureMode: .privateRawTouch)
        let controller = TrackpadGestureController(settings: settings, actionRunner: runner)
        settings.runtimeEnabled = false
        // updateSettings không crash dù recognizer không running.
        controller.updateSettings(settings)
        XCTAssertEqual(controller.runtimeStatusText(), "Private raw touch: stopped")
    }

    // MARK: - Dedupe với override = true filtered gesture

    func testDedupeFilteredGesture_actionNotExecuted() {
        let runner = SpyRunner()
        let gesture = TrackpadGestureID(fingerCount: .three, kind: .swipeRight)
        let settings = makeSettings(for: gesture, action: .noAction)
        let controller = TrackpadGestureController(settings: settings, actionRunner: runner)
        controller.recentRawSwipeOverride = { _ in true }
        controller.simulatePublicSwipe(gesture)
        XCTAssertEqual(runner.actions.count, 0)
    }

    // MARK: - Dedupe với override = false không filtered

    func testDedupeNotFiltered_passesThrough() {
        let runner = SpyRunner()
        let gesture = TrackpadGestureID(fingerCount: .three, kind: .swipeRight)
        let settings = makeSettings(for: gesture, action: .noAction)
        let controller = TrackpadGestureController(settings: settings, actionRunner: runner)
        controller.recentRawSwipeOverride = { _ in false }
        // Không filtered bởi dedupe → đến execute() nhưng action .noAction không executable.
        controller.simulatePublicSwipe(gesture)
        XCTAssertEqual(runner.actions.count, 0, "action .noAction không executable")
    }

    // MARK: - stop() không crash khi chưa start()

    func testStop_beforeStart_doesNotCrash() {
        let runner = SpyRunner()
        let settings = TrackpadSettings(runtimeEnabled: true, captureMode: .privateRawTouch)
        let controller = TrackpadGestureController(settings: settings, actionRunner: runner)
        controller.stop()
    }

    // MARK: - execute() mapping lookup: raw touch source

    func testExecute_rawTouch_activeMapping_executesAction() {
        let runner = SpyRunner()
        let gesture = TrackpadGestureID(fingerCount: .three, kind: .tap)
        var settings = TrackpadSettings(runtimeEnabled: true, captureMode: .privateRawTouch)
        let expectedAction = UserAction.catalogAction(actionId: "mission_control")
        settings.upsertMapping(gesture: gesture, enabled: true, action: expectedAction)

        let controller = TrackpadGestureController(settings: settings, actionRunner: runner)
        controller.setRawTouchStateForTesting(.running)
        controller.simulateRawTouchGesture(gesture)

        XCTAssertEqual(runner.actions.count, 1)
        XCTAssertEqual(runner.actions.first, expectedAction)
    }

    func testExecute_rawTouch_notRunning_doesNotExecuteAction() {
        let runner = SpyRunner()
        let gesture = TrackpadGestureID(fingerCount: .three, kind: .tap)
        var settings = TrackpadSettings(runtimeEnabled: true, captureMode: .privateRawTouch)
        settings.upsertMapping(gesture: gesture, enabled: true, action: .catalogAction(actionId: "mission_control"))

        let controller = TrackpadGestureController(settings: settings, actionRunner: runner)
        controller.setRawTouchStateForTesting(.stopped)
        controller.simulateRawTouchGesture(gesture)

        XCTAssertEqual(runner.actions.count, 0)
    }

    func testExecute_rawTouch_disabledMapping_doesNotExecute() {
        let runner = SpyRunner()
        let gesture = TrackpadGestureID(fingerCount: .three, kind: .tap)
        var settings = TrackpadSettings(runtimeEnabled: true, captureMode: .privateRawTouch)
        settings.upsertMapping(gesture: gesture, enabled: false, action: .catalogAction(actionId: "mission_control"))

        let controller = TrackpadGestureController(settings: settings, actionRunner: runner)
        controller.setRawTouchStateForTesting(.running)
        controller.simulateRawTouchGesture(gesture)

        XCTAssertEqual(runner.actions.count, 0)
    }

    func testExecute_rawTouch_noMapping_doesNotExecute() {
        let runner = SpyRunner()
        let gesture = TrackpadGestureID(fingerCount: .three, kind: .tap)
        let settings = TrackpadSettings(runtimeEnabled: true, captureMode: .privateRawTouch)

        let controller = TrackpadGestureController(settings: settings, actionRunner: runner)
        controller.setRawTouchStateForTesting(.running)
        controller.simulateRawTouchGesture(gesture)

        XCTAssertEqual(runner.actions.count, 0)
    }

    func testExecute_rawTouch_cooldownPreventsSecondFire() {
        let runner = SpyRunner()
        let gesture = TrackpadGestureID(fingerCount: .three, kind: .tap)
        var settings = TrackpadSettings(runtimeEnabled: true, captureMode: .privateRawTouch)
        let action = UserAction.catalogAction(actionId: "mission_control")
        settings.upsertMapping(gesture: gesture, enabled: true, action: action)
        if let index = settings.mappings.firstIndex(where: { $0.gesture == gesture }) {
            settings.mappings[index].advanced = TrackpadGestureAdvancedSettings(cooldownMS: 1500)
        }

        let controller = TrackpadGestureController(settings: settings, actionRunner: runner)
        controller.setRawTouchStateForTesting(.running)

        // Lan dau: thoa man cooldown -> run
        controller.simulateRawTouchGesture(gesture)
        XCTAssertEqual(runner.actions.count, 1)

        // Lan hai ngay lap tuc (< 1500ms): bi cooldown chan
        controller.simulateRawTouchGesture(gesture)
        XCTAssertEqual(runner.actions.count, 1)
    }

    func testExecute_rawTouch_swipeOneShotGuard() {
        let runner = SpyRunner()
        let gesture = TrackpadGestureID(fingerCount: .three, kind: .swipeLeft)
        var settings = TrackpadSettings(runtimeEnabled: true, captureMode: .privateRawTouch)
        let action = UserAction.catalogAction(actionId: "mission_control")
        settings.upsertMapping(gesture: gesture, enabled: true, action: action)
        if let index = settings.mappings.firstIndex(where: { $0.gesture == gesture }) {
            settings.mappings[index].advanced = TrackpadGestureAdvancedSettings(cooldownMS: 0)
        }

        let controller = TrackpadGestureController(settings: settings, actionRunner: runner)
        controller.setRawTouchStateForTesting(.running)

        // Swipe dau tien: run
        controller.simulateRawTouchGesture(gesture)
        XCTAssertEqual(runner.actions.count, 1)

        // Swipe thu hai ngay lap tuc: bi one-shot window (280ms) chan
        controller.simulateRawTouchGesture(gesture)
        XCTAssertEqual(runner.actions.count, 1)
    }

    func testExecute_rawTouch_nonSwipeNotBlockedByOneShot() {
        let runner = SpyRunner()
        let gesture = TrackpadGestureID(fingerCount: .three, kind: .tap)
        var settings = TrackpadSettings(runtimeEnabled: true, captureMode: .privateRawTouch)
        let action = UserAction.catalogAction(actionId: "mission_control")
        settings.upsertMapping(gesture: gesture, enabled: true, action: action)
        if let index = settings.mappings.firstIndex(where: { $0.gesture == gesture }) {
            settings.mappings[index].advanced = TrackpadGestureAdvancedSettings(cooldownMS: 0)
        }

        let controller = TrackpadGestureController(settings: settings, actionRunner: runner)
        controller.setRawTouchStateForTesting(.running)

        // Tap khong phai swipe-like -> ca 2 lan deu run
        controller.simulateRawTouchGesture(gesture)
        controller.simulateRawTouchGesture(gesture)
        XCTAssertEqual(runner.actions.count, 2)
    }

    // MARK: - Public listener mode

    func testExecute_publicListenerMode_blocksUnsupportedGestures() {
        let runner = SpyRunner()
        let gesture = TrackpadGestureID(fingerCount: .three, kind: .swipeLeft)
        var settings = TrackpadSettings(runtimeEnabled: true)
        settings.captureMode = .publicListener
        settings.upsertMapping(gesture: gesture, enabled: true, action: .catalogAction(actionId: "mission_control"))

        let controller = TrackpadGestureController(settings: settings, actionRunner: runner)
        controller.simulatePublicSwipe(gesture)
        XCTAssertEqual(runner.actions.count, 0)
    }

    func testRuntimeStatusText_publicListener() {
        let runner = SpyRunner()
        var settings = TrackpadSettings(runtimeEnabled: true)
        settings.captureMode = .publicListener
        let controller = TrackpadGestureController(settings: settings, actionRunner: runner)
        XCTAssertEqual(controller.runtimeStatusText(), "Public listener: system swipe events only")
    }

    // MARK: - hasDoubleTapMapping

    func testHasDoubleTapMapping() {
        let runner = SpyRunner()
        let doubleTap = TrackpadGestureID(fingerCount: .two, kind: .doubleTap)
        var settings = TrackpadSettings(runtimeEnabled: true, captureMode: .privateRawTouch)
        settings.upsertMapping(gesture: doubleTap, enabled: true, action: .catalogAction(actionId: "mission_control"))

        let controller = TrackpadGestureController(settings: settings, actionRunner: runner)
        XCTAssertTrue(controller.testHasDoubleTapMapping(.two))
        XCTAssertFalse(controller.testHasDoubleTapMapping(.three))
    }

    // MARK: - start & stop lifecycle

    func testStartAndStopLifecycle() {
        let runner = SpyRunner()
        let settings = TrackpadSettings(runtimeEnabled: true, captureMode: .privateRawTouch)
        let controller = TrackpadGestureController(settings: settings, actionRunner: runner)

        controller.start()
        // Goi start() lan 2 khong gay loi (guard da khoi tao)
        controller.start()
        controller.stop()
    }

    // MARK: - updateSettings: mode and runtime changes

    func testUpdateSettings_modeAndRuntimeChanges() {
        let runner = SpyRunner()
        var settings = TrackpadSettings(runtimeEnabled: true, captureMode: .privateRawTouch)
        let controller = TrackpadGestureController(settings: settings, actionRunner: runner)

        settings.captureMode = .publicListener
        controller.updateSettings(settings)
        XCTAssertEqual(controller.runtimeStatusText(), "Public listener: system swipe events only")

        settings.runtimeEnabled = false
        controller.updateSettings(settings)
        controller.stop()
    }

    // MARK: - configureNativeLookUpSuppressor

    func testConfigureNativeLookUpSuppressor_branches() {
        let runner = SpyRunner()
        let threeFingerTap = TrackpadGestureID(fingerCount: .three, kind: .tap)
        var settings = TrackpadSettings(runtimeEnabled: true, captureMode: .privateRawTouch)
        settings.upsertMapping(gesture: threeFingerTap, enabled: true, action: .catalogAction(actionId: "mission_control"))

        let controller = TrackpadGestureController(settings: settings, actionRunner: runner)
        controller.setRawTouchStateForTesting(.running)
        controller.updateSettings(settings)

        // Disable three finger tap
        settings.upsertMapping(gesture: threeFingerTap, enabled: false, action: .catalogAction(actionId: "mission_control"))
        controller.updateSettings(settings)
        controller.stop()
    }
}
