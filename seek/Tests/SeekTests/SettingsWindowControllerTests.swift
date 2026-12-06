import AppKit
import AppzUI
import Foundation
import Testing

// MARK: - SettingsWindowControllerTests (F1)

// Tests the pure isWindowReachable(frame:visibleFrames:minimumArea:) production function.
// All geometry is exercised purely on CGRect values — no real NSScreen required.

@Suite("SettingsWindowController")
struct SettingsWindowControllerTests {
    // MARK: - Single screen

    @Test func windowFullyOnScreenIsReachable() {
        let screen = CGRect(x: 0, y: 0, width: 2560, height: 1600)
        let win = CGRect(x: 100, y: 100, width: 500, height: 400)
        #expect(AppzSettingsWindowController.isWindowReachable(frame: win, visibleFrames: [screen]) == true)
    }

    @Test func windowFullyOffScreenIsNotReachable() {
        let screen = CGRect(x: 0, y: 0, width: 2560, height: 1600)
        let win = CGRect(x: 3000, y: 3000, width: 500, height: 400)
        #expect(AppzSettingsWindowController.isWindowReachable(frame: win, visibleFrames: [screen]) == false)
    }

    @Test func windowPartiallyOnScreenWithLargeOverlapIsReachable() {
        let screen = CGRect(x: 0, y: 0, width: 2560, height: 1600)
        // 50 × 400 = 20 000 ≥ 100
        let win = CGRect(x: 2510, y: 0, width: 500, height: 400)
        #expect(AppzSettingsWindowController.isWindowReachable(frame: win, visibleFrames: [screen]) == true)
    }

    @Test func windowWithTinyCornerOverlapBelowMinimumIsNotReachable() {
        let screen = CGRect(x: 0, y: 0, width: 2560, height: 1600)
        // 5 × 5 = 25 < 100 — corner barely touching
        let win = CGRect(x: 2555, y: 1595, width: 500, height: 400)
        #expect(AppzSettingsWindowController.isWindowReachable(frame: win, visibleFrames: [screen], minimumArea: 100) == false)
    }

    @Test func windowJustTouchingEdgeExactlyAtMinimumIsReachable() {
        let screen = CGRect(x: 0, y: 0, width: 2560, height: 1600)
        // 10 × 10 = 100 == 100 — exactly at the threshold
        let win = CGRect(x: 2550, y: 1590, width: 500, height: 400)
        #expect(AppzSettingsWindowController.isWindowReachable(frame: win, visibleFrames: [screen], minimumArea: 100) == true)
    }

    @Test func overlapBelowMinimumAreaIsNotReachable() {
        let screen = CGRect(x: 0, y: 0, width: 2560, height: 1600)
        // 1 × 1 = 1 < 2
        let win = CGRect(x: 2559, y: 1599, width: 500, height: 400)
        #expect(AppzSettingsWindowController.isWindowReachable(frame: win, visibleFrames: [screen], minimumArea: 2) == false)
    }

    @Test func overlapAboveCustomMinimumAreaIsReachable() {
        let screen = CGRect(x: 0, y: 0, width: 2560, height: 1600)
        // 1 × 1 = 1 ≥ 1
        let win = CGRect(x: 2559, y: 1599, width: 500, height: 400)
        #expect(AppzSettingsWindowController.isWindowReachable(frame: win, visibleFrames: [screen], minimumArea: 1) == true)
    }

    // MARK: - Multi-monitor (two side-by-side screens)

    @Test func windowOffAllScreensInMultiMonitorSetupIsNotReachable() {
        let left = CGRect(x: 0, y: 0, width: 2560, height: 1440)
        let right = CGRect(x: 2560, y: 0, width: 1920, height: 1080)
        let win = CGRect(x: 5000, y: 0, width: 500, height: 400)
        #expect(AppzSettingsWindowController.isWindowReachable(frame: win, visibleFrames: [left, right]) == false)
    }

    @Test func windowOnSecondScreenIsReachable() {
        let left = CGRect(x: 0, y: 0, width: 2560, height: 1440)
        let right = CGRect(x: 2560, y: 0, width: 1920, height: 1080)
        let win = CGRect(x: 2600, y: 100, width: 500, height: 400)
        #expect(AppzSettingsWindowController.isWindowReachable(frame: win, visibleFrames: [left, right]) == true)
    }

    // MARK: - Screen with negative origin

    @Test func windowOnScreenWithNegativeOriginIsReachable() {
        // macOS allows screens to have negative coordinates (secondary screen to the left).
        let leftOfMain = CGRect(x: -1920, y: 0, width: 1920, height: 1080)
        let win = CGRect(x: -1800, y: 100, width: 500, height: 400)
        #expect(AppzSettingsWindowController.isWindowReachable(frame: win, visibleFrames: [leftOfMain]) == true)
    }

    // MARK: - Empty screen list

    @Test func noScreensMeansNotReachable() {
        let win = CGRect(x: 0, y: 0, width: 500, height: 400)
        #expect(AppzSettingsWindowController.isWindowReachable(frame: win, visibleFrames: []) == false)
    }
}
