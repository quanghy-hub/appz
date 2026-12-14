import AppKit
import ApplicationServices
import AppzPermissions
import TapMouseCore
import XCTest

private final class LockedValue<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var _value: T

    init(_ value: T) {
        _value = value
    }

    var value: T {
        get {
            lock.lock()
            defer { lock.unlock() }
            return _value
        }
        set {
            lock.lock()
            defer { lock.unlock() }
            _value = newValue
        }
    }
}

final class ActionRunnerSystemTests: XCTestCase {
    // MARK: - MouseScrollSettings Storage & Update

    func testMouseScrollSettingsStorageAndUpdate() {
        let runner = ActionRunner()
        XCTAssertEqual(runner.mouseScrollSettings, MouseScrollSettings.default)

        var newSettings = MouseScrollSettings()
        newSettings.horizontalScrollMode = .lineSteps
        newSettings.horizontalScrollLines = 5
        runner.updateMouseScrollSettings(newSettings)

        XCTAssertEqual(runner.mouseScrollSettings.horizontalScrollMode, .lineSteps)
        XCTAssertEqual(runner.mouseScrollSettings.horizontalScrollLines, 5)
    }

    // MARK: - Horizontal Scroll Delta Math

    func testHorizontalScrollDeltaPixelSteps() {
        let runner = ActionRunner()
        var settings = MouseScrollSettings()
        settings.horizontalScrollMode = .pixelSteps
        settings.horizontalScrollPixels = 32
        runner.updateMouseScrollSettings(settings)

        let rightDelta = runner.horizontalScrollDelta(direction: 1)
        XCTAssertEqual(rightDelta.value, 32)
        XCTAssertEqual(rightDelta.unit, .pixel)
        XCTAssertTrue(rightDelta.isContinuous)

        let leftDelta = runner.horizontalScrollDelta(direction: -1)
        XCTAssertEqual(leftDelta.value, -32)
        XCTAssertEqual(leftDelta.unit, .pixel)
        XCTAssertTrue(leftDelta.isContinuous)
    }

    func testHorizontalScrollDeltaMacOSAccelerated() {
        let runner = ActionRunner()
        var settings = MouseScrollSettings()
        settings.horizontalScrollMode = .macOSAccelerated
        settings.horizontalScrollPixels = 20
        runner.updateMouseScrollSettings(settings)

        let delta = runner.horizontalScrollDelta(direction: 1)
        XCTAssertEqual(delta.value, 20)
        XCTAssertEqual(delta.unit, .pixel)
        XCTAssertTrue(delta.isContinuous)
    }

    func testHorizontalScrollDeltaLineSteps() {
        let runner = ActionRunner()
        var settings = MouseScrollSettings()
        settings.horizontalScrollMode = .lineSteps
        settings.horizontalScrollLines = 3
        runner.updateMouseScrollSettings(settings)

        let rightDelta = runner.horizontalScrollDelta(direction: 1)
        XCTAssertEqual(rightDelta.value, 3)
        XCTAssertEqual(rightDelta.unit, .line)
        XCTAssertFalse(rightDelta.isContinuous)

        let leftDelta = runner.horizontalScrollDelta(direction: -1)
        XCTAssertEqual(leftDelta.value, -3)
        XCTAssertEqual(leftDelta.unit, .line)
        XCTAssertFalse(leftDelta.isContinuous)
    }

    // MARK: - makeHorizontalScrollEvent Fields

    func testMakeHorizontalScrollEventContinuous() {
        let runner = ActionRunner()
        let delta = ActionRunner.HorizontalScrollDelta(
            value: 40,
            unit: .pixel,
            isContinuous: true
        )
        let location = CGPoint(x: 200, y: 350)

        guard let event = runner.makeHorizontalScrollEvent(delta: delta, location: location, label: "testContinuous") else {
            XCTFail("Failed to create continuous scroll event")
            return
        }

        XCTAssertEqual(event.location.x, 200)
        XCTAssertEqual(event.location.y, 350)
        XCTAssertEqual(event.getIntegerValueField(.eventSourceUserData), TapMouseConstants.eventSourceTag)
        XCTAssertEqual(event.getIntegerValueField(.scrollWheelEventDeltaAxis1), 0)
        XCTAssertEqual(event.getIntegerValueField(.scrollWheelEventDeltaAxis2), 0)
        XCTAssertEqual(event.getDoubleValueField(.scrollWheelEventPointDeltaAxis1), 0)
        XCTAssertEqual(event.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1), 0)
        XCTAssertEqual(event.getIntegerValueField(.scrollWheelEventIsContinuous), 1)
        XCTAssertEqual(event.ioHIDScrollY, 0)
    }

    func testMakeHorizontalScrollEventNonContinuous() {
        let runner = ActionRunner()
        let delta = ActionRunner.HorizontalScrollDelta(
            value: -4,
            unit: .line,
            isContinuous: false
        )
        let location = CGPoint(x: 100, y: 150)

        guard let event = runner.makeHorizontalScrollEvent(delta: delta, location: location, label: "testNonContinuous") else {
            XCTFail("Failed to create non-continuous scroll event")
            return
        }

        XCTAssertEqual(event.location.x, 100)
        XCTAssertEqual(event.location.y, 150)
        XCTAssertEqual(event.getIntegerValueField(.scrollWheelEventDeltaAxis1), 0)
        XCTAssertEqual(event.getIntegerValueField(.scrollWheelEventDeltaAxis2), -4)
        XCTAssertEqual(event.getDoubleValueField(.scrollWheelEventPointDeltaAxis2), 0)
        XCTAssertEqual(event.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2), 0)
        XCTAssertEqual(event.getIntegerValueField(.scrollWheelEventIsContinuous), 0)
        XCTAssertEqual(event.ioHIDScrollX, 0)
    }

    // MARK: - postHorizontalScroll Posting

    func testPostHorizontalScrollPostsSessionEvent() {
        let lock = NSLock()
        var postedEvents: [(CGEvent, EventPostTarget)] = []
        let manualScheduler = ManualScheduler()

        let runner = ActionRunner(
            scheduler: manualScheduler,
            eventPoster: { event, target in
                lock.lock()
                postedEvents.append((event, target))
                lock.unlock()
            },
            isAccessibilityTrusted: { true }
        )

        runner.postHorizontalScroll(direction: 1, label: "scrollRight")

        lock.lock()
        let count = postedEvents.count
        let target = postedEvents.first?.1
        lock.unlock()

        XCTAssertEqual(count, 1)
        XCTAssertEqual(target, .tap(.cgSessionEventTap))
    }

    // MARK: - Process Launcher Seam: AppleScript, Shell, Keystroke

    func testRunAppleScriptUsesProcessLauncher() {
        let expectation = expectation(description: "AppleScript launched")
        let recordedURL = LockedValue<URL?>(nil)
        let recordedArgs = LockedValue<[String]?>(nil)

        let runner = ActionRunner(
            processLauncher: { url, args, _ in
                recordedURL.value = url
                recordedArgs.value = args
                expectation.fulfill()
            }
        )

        runner.runAppleScript("beep 2", label: "testBeep")
        wait(for: [expectation], timeout: 2.0)

        XCTAssertEqual(recordedURL.value?.path, "/usr/bin/osascript")
        XCTAssertEqual(recordedArgs.value, ["-e", "beep 2"])
    }

    func testRunAppleScriptSystemKeystrokeUsesProcessLauncher() {
        let expectation = expectation(description: "Keystroke script launched")
        let recordedURL = LockedValue<URL?>(nil)
        let recordedArgs = LockedValue<[String]?>(nil)

        let runner = ActionRunner(
            processLauncher: { url, args, _ in
                recordedURL.value = url
                recordedArgs.value = args
                expectation.fulfill()
            }
        )

        runner.runAppleScriptSystemKeystroke(keyCode: 124, modifiers: ["command down", "option down"], label: "testKeystroke")
        wait(for: [expectation], timeout: 2.0)

        XCTAssertEqual(recordedURL.value?.path, "/usr/bin/osascript")
        XCTAssertEqual(recordedArgs.value?.count, 2)
        XCTAssertEqual(recordedArgs.value?[0], "-e")
        XCTAssertTrue(recordedArgs.value?[1].contains("key code 124 using {command down, option down}") == true)
    }

    func testRunShellCommandUsesProcessLauncher() {
        let expectation = expectation(description: "Shell command launched")
        let recordedURL = LockedValue<URL?>(nil)
        let recordedArgs = LockedValue<[String]?>(nil)

        let runner = ActionRunner(
            processLauncher: { url, args, _ in
                recordedURL.value = url
                recordedArgs.value = args
                expectation.fulfill()
            }
        )

        runner.runShellCommand("echo 'TapMouse testing'")
        wait(for: [expectation], timeout: 2.0)

        XCTAssertEqual(recordedURL.value?.path, "/bin/zsh")
        XCTAssertEqual(recordedArgs.value, ["-lc", "echo 'TapMouse testing'"])
    }

    func testProcessLauncherHandlesThrowGracefully() {
        let expectation = expectation(description: "Throw handled")
        struct DummyError: Error {}

        let runner = ActionRunner(
            processLauncher: { _, _, _ in
                expectation.fulfill()
                throw DummyError()
            }
        )

        // Should log error without crashing
        runner.runShellCommand("failing command")
        wait(for: [expectation], timeout: 2.0)
    }

    // MARK: - URL and App Openers

    func testOpenURLValidAndInvalid() {
        let openedURL = LockedValue<URL?>(nil)
        let runner = ActionRunner(
            urlOpener: { openedURL.value = $0 }
        )

        runner.openURL("https://example.com/tapmouse")
        XCTAssertEqual(openedURL.value?.absoluteString, "https://example.com/tapmouse")

        openedURL.value = nil
        runner.openURL("") // empty string is not a valid absolute URL for scheme
        XCTAssertNil(openedURL.value)
    }

    func testOpenSystemApplicationMissingFile() {
        let openedURL = LockedValue<URL?>(nil)
        let runner = ActionRunner(
            appOpener: { openedURL.value = $0 }
        )

        runner.openSystemApplication(path: "/nonexistent/app/\(UUID().uuidString)", label: "missing")
        XCTAssertNil(openedURL.value)
    }

    func testOpenAppMissingBundleIdentifier() {
        let openedURL = LockedValue<URL?>(nil)
        let runner = ActionRunner(
            appOpener: { openedURL.value = $0 }
        )

        runner.openApp(bundleIdentifier: "com.invalid.nonexistent.\(UUID().uuidString)")
        XCTAssertNil(openedURL.value)
    }

    // MARK: - ActionRunner.run Dispatching

    func testActionRunnerRunUserActions() {
        let openedURL = LockedValue<URL?>(nil)
        let shellCommands = LockedValue<[String]>([])
        let expectation = expectation(description: "Shell executed")

        let runner = ActionRunner(
            processLauncher: { _, args, _ in
                if args.count >= 2, args[0] == "-lc" {
                    shellCommands.value.append(args[1])
                    expectation.fulfill()
                }
            },
            urlOpener: { openedURL.value = $0 }
        )

        // Run URL action
        runner.run(.openURL("https://github.com"))
        XCTAssertEqual(openedURL.value?.absoluteString, "https://github.com")

        // Run shell action
        runner.run(.shellCommand("uptime"))
        wait(for: [expectation], timeout: 2.0)
        XCTAssertEqual(shellCommands.value, ["uptime"])

        // Run noAction (should skip cleanly)
        runner.run(.noAction)

        // Describe application helper
        XCTAssertEqual(runner.describeApplication(nil), "none")
    }

    // MARK: - PermissionManager Pure Checks

    @MainActor
    func testPermissionManagerItemsAndCoordinator() {
        let manager = PermissionManager()

        XCTAssertEqual(PermissionManager.accessibilityItem.id, "accessibility")
        XCTAssertEqual(PermissionManager.accessibilityItem.type, .accessibility)
        XCTAssertTrue(PermissionManager.accessibilityItem.isRequired)

        XCTAssertEqual(PermissionManager.inputMonitoringItem.id, "inputMonitoring")
        XCTAssertEqual(PermissionManager.inputMonitoringItem.type, .inputMonitoring)
        XCTAssertFalse(PermissionManager.inputMonitoringItem.isRequired)

        XCTAssertEqual(manager.coordinator.items.count, 2)
        XCTAssertFalse(manager.lastCheckTime.timeIntervalSince1970 == 0)

        var grantedCalled = false
        manager.onAccessibilityGranted = { grantedCalled = true }
        XCTAssertNotNil(manager.onAccessibilityGranted)
        manager.onAccessibilityGranted?()
        XCTAssertTrue(grantedCalled)

        var changedCalled = false
        manager.onPermissionsChanged = { changedCalled = true }
        XCTAssertNotNil(manager.onPermissionsChanged)
        manager.onPermissionsChanged?()
        XCTAssertTrue(changedCalled)

        _ = manager.checkPermissions(notifyIfChanged: false)
        manager.stopMonitoring()
    }
}
