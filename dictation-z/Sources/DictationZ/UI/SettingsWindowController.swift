import AppKit
import AppzUI
import SwiftUI

/// Cửa sổ Settings của Dictation-Z: kích thước cố định, dùng chung lifecycle từ AppzUI.
@MainActor
final class SettingsWindowController: AppzSettingsWindowController {
    init(preferences: DictationPreferences) {
        super.init(
            title: "Dictation-Z",
            sizing: .fixed(NSSize(width: 560, height: 640)),
            styleMask: [.titled, .closable, .miniaturizable]
        ) {
            SettingsView(preferences: preferences)
        }
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}
