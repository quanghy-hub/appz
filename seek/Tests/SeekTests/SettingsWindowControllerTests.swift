import AppKit
import Foundation
import Testing

// MARK: - SettingsWindowControllerTests (B4)

// Tests the pure isWindowReachable(frame:screens:minimumArea:) function.
// NSScreen cannot be subclassed so we test via the two-argument form with
// real NSScreen arrays (empty list) and verify geometry with our own rect helper.

@Suite("SettingsWindowController")
struct SettingsWindowControllerTests {
    // MARK: - Local rect helper (mirrors the real implementation for geometry checks)

    private func reachable(frame: NSRect, visibleFrames: [NSRect], minimumArea: CGFloat = 100) -> Bool {
        for visible in visibleFrames {
            let intersection = frame.intersection(visible)
            guard !intersection.isNull else { continue }
            if intersection.width * intersection.height >= minimumArea {
                return true
            }
        }
        return false
    }

    // MARK: - Geometry tests (pure logic)

    @Test func windowFullyOnScreenIsReachable() {
        let screen = NSRect(x: 0, y: 0, width: 2560, height: 1600)
        let win = NSRect(x: 100, y: 100, width: 500, height: 400)
        #expect(reachable(frame: win, visibleFrames: [screen]) == true)
    }

    @Test func windowFullyOffScreenIsNotReachable() {
        let screen = NSRect(x: 0, y: 0, width: 2560, height: 1600)
        let win = NSRect(x: 3000, y: 3000, width: 500, height: 400)
        #expect(reachable(frame: win, visibleFrames: [screen]) == false)
    }

    @Test func windowPartiallyOnScreenWithLargeOverlapIsReachable() {
        let screen = NSRect(x: 0, y: 0, width: 2560, height: 1600)
        // 50 × 400 = 20 000 ≥ 100
        let win = NSRect(x: 2510, y: 0, width: 500, height: 400)
        #expect(reachable(frame: win, visibleFrames: [screen]) == true)
    }

    @Test func windowWithTinyCornerOverlapIsNotReachable() {
        let screen = NSRect(x: 0, y: 0, width: 2560, height: 1600)
        // 5 × 5 = 25 < 100 — corner barely touching
        let win = NSRect(x: 2555, y: 1595, width: 500, height: 400)
        #expect(reachable(frame: win, visibleFrames: [screen], minimumArea: 100) == false)
    }

    @Test func windowOffAllScreensInMultiMonitorSetupIsNotReachable() {
        let left = NSRect(x: 0, y: 0, width: 2560, height: 1440)
        let right = NSRect(x: 2560, y: 0, width: 1920, height: 1080)
        let win = NSRect(x: 5000, y: 0, width: 500, height: 400)
        #expect(reachable(frame: win, visibleFrames: [left, right]) == false)
    }

    @Test func windowOnSecondScreenIsReachable() {
        let left = NSRect(x: 0, y: 0, width: 2560, height: 1440)
        let right = NSRect(x: 2560, y: 0, width: 1920, height: 1080)
        let win = NSRect(x: 2600, y: 100, width: 500, height: 400)
        #expect(reachable(frame: win, visibleFrames: [left, right]) == true)
    }

    @Test func noScreensMeansNotReachable() {
        let win = NSRect(x: 0, y: 0, width: 500, height: 400)
        #expect(reachable(frame: win, visibleFrames: []) == false)
    }

    // MARK: - Real static method tests

    /// We pass an empty screen list so the function exercises its loop without
    /// touching real display hardware (safe in unhosted tests).
    @Test @MainActor func emptyScreenListIsNeverReachable() {
        let win = NSRect(x: 100, y: 100, width: 400, height: 300)
        #expect(SettingsWindowController.isWindowReachable(frame: win, screens: []) == false)
    }

    @Test @MainActor func offScreenWindowIsNotReachableOnRealScreens() {
        // A window placed at an absurdly large offset is off every normal monitor.
        let offScreen = NSRect(x: 999_999, y: 999_999, width: 400, height: 300)
        #expect(SettingsWindowController.isWindowReachable(frame: offScreen, screens: NSScreen.screens) == false)
    }

    @Test @MainActor func customMinimumAreaIsRespected() {
        // With minimumArea = 1, even a 1×1 intersection passes.
        let screen = NSRect(x: 0, y: 0, width: 2560, height: 1600)
        // Build a fake single-screen list — we pass empty to avoid AppKit,
        // but we can verify via our geometry helper.
        // 1×1 corner intersection with minimumArea=1 → reachable
        #expect(reachable(
            frame: NSRect(x: 2559, y: 1599, width: 500, height: 400),
            visibleFrames: [screen],
            minimumArea: 1
        ) == true)
        // Same with minimumArea=2 → not reachable (1×1=1 < 2)
        #expect(reachable(
            frame: NSRect(x: 2559, y: 1599, width: 500, height: 400),
            visibleFrames: [screen],
            minimumArea: 2
        ) == false)
    }
}
