import Foundation
import TapMouseCore
import XCTest

final class SettingsConfigArchiveTests: XCTestCase {
    func testEncodeDecodeRoundTrip() throws {
        var config = AppConfig()
        config.general.launchAtLogin = true
        config.mouseScroll.horizontalScrollMode = .pixelSteps
        config.mouseScroll.horizontalScrollPixels = 48

        let layer = HoldLayer(
            primaryButton: .button3,
            enabled: true,
            secondaryMappings: [
                SecondaryMapping(
                    secondary: .button(.button4),
                    enabled: true,
                    action: .shellCommand("echo hold_combo")
                )
            ]
        )
        config.holdCombo.layers = [layer]

        let profile = ButtonActionProfile(
            button: .button4,
            mappings: [
                ButtonActionMapping(
                    trigger: .singleClick,
                    enabled: true,
                    action: .shellCommand("echo button_action")
                )
            ]
        )
        config.buttonActions.profiles = [profile]

        config.trackpad.upsertMapping(
            gesture: TrackpadGestureID(fingerCount: .three, kind: .swipeUp),
            enabled: true,
            action: .shellCommand("echo trackpad_swipe")
        )

        let encodedData = try SettingsConfigArchive.encode(config)
        XCTAssertFalse(encodedData.isEmpty)

        let decodedConfig = try SettingsConfigArchive.decode(encodedData)
        XCTAssertEqual(decodedConfig.general.launchAtLogin, true)
        XCTAssertEqual(decodedConfig.mouseScroll.horizontalScrollMode, .pixelSteps)
        XCTAssertEqual(decodedConfig.mouseScroll.horizontalScrollPixels, 48)

        let commands = SettingsConfigArchive.shellCommands(in: decodedConfig)
        XCTAssertEqual(commands.count, 3)
        XCTAssertTrue(commands.contains("echo hold_combo"))
        XCTAssertTrue(commands.contains("echo button_action"))
        XCTAssertTrue(commands.contains("echo trackpad_swipe"))
    }

    func testDecodeInvalidDataThrows() {
        let invalidData = Data("This is not valid JSON".utf8)
        XCTAssertThrowsError(try SettingsConfigArchive.decode(invalidData))
    }

    func testShellCommandsExtractionIncludesAllShellCommands() {
        var config = AppConfig()

        // 1. Hold combo: one shell enabled, one shell disabled, one non-shell
        let layer = HoldLayer(
            primaryButton: .button3,
            enabled: true,
            secondaryMappings: [
                SecondaryMapping(
                    secondary: .button(.button4),
                    enabled: true,
                    action: .shellCommand("active_combo_cmd")
                ),
                SecondaryMapping(
                    secondary: .button(.middle),
                    enabled: false,
                    action: .shellCommand("disabled_combo_cmd")
                ),
                SecondaryMapping(
                    secondary: .scroll(.up),
                    enabled: true,
                    action: .noAction
                )
            ]
        )
        config.holdCombo.layers = [layer]

        // 2. Button actions: one shell enabled, one catalog action
        let profile = ButtonActionProfile(
            button: .button4,
            mappings: [
                ButtonActionMapping(
                    trigger: .doubleClick,
                    enabled: true,
                    action: .shellCommand("active_button_cmd")
                ),
                ButtonActionMapping(
                    trigger: .singleClick,
                    enabled: true,
                    action: .catalogAction(actionId: "missionControl")
                )
            ]
        )
        config.buttonActions.profiles = [profile]

        // 3. Trackpad: one shell enabled, one disabled
        config.trackpad.upsertMapping(
            gesture: TrackpadGestureID(fingerCount: .two, kind: .swipeLeft),
            enabled: true,
            action: .shellCommand("active_trackpad_cmd")
        )
        config.trackpad.upsertMapping(
            gesture: TrackpadGestureID(fingerCount: .four, kind: .swipeDown),
            enabled: false,
            action: .shellCommand("disabled_trackpad_cmd")
        )

        let commands = SettingsConfigArchive.shellCommands(in: config)
        XCTAssertEqual(commands, [
            "active_combo_cmd",
            "disabled_combo_cmd",
            "active_button_cmd",
            "disabled_trackpad_cmd",
            "active_trackpad_cmd"
        ])
    }

    func testShellCommandsEmptyWhenNoShellActions() {
        let config = AppConfig.default
        let commands = SettingsConfigArchive.shellCommands(in: config)
        XCTAssertTrue(commands.isEmpty)
    }
}
