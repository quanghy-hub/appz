import AppKit
import AppzUI
import SwiftUI

struct ScreenRecordingSettingsSection: View {
    @ObservedObject var settings: ScreenRecordingSettings
    var onDirectoryChosen: (URL) -> Void

    init(
        settings: ScreenRecordingSettings = .shared,
        onDirectoryChosen: ((URL) -> Void)? = nil
    ) {
        self.settings = settings
        if let onDirectoryChosen {
            self.onDirectoryChosen = onDirectoryChosen
        } else {
            self.onDirectoryChosen = { [settings] url in
                settings.outputDirectoryPath = url.path
            }
        }
    }

    var body: some View {
        AppzSettingsCard(title: "Screen Recording", icon: "record.circle.fill") {
            AppzSettingsRow(title: "Save folder:", subtitle: "Destination folder for video captures", icon: "folder") {
                HStack(spacing: 6) {
                    Text(displayFolderPath)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(maxWidth: 180, alignment: .trailing)

                    Button(action: { chooseOutputDirectory() }, label: {
                        Text("Choose...")
                            .font(.system(size: 11))
                    })
                    .controlSize(.small)
                }
            }

            AppzSettingsDivider()

            ShortcutSettingRow(
                title: "Record window:",
                subtitle: "Toggle window recording",
                icon: "video.badge.waveform",
                text: $settings.windowShortcutText
            )
        }
    }

    private var displayFolderPath: String {
        SettingsLogic.displayFolderName(for: settings.outputDirectoryPath)
    }

    func chooseOutputDirectory(
        runner: ((NSOpenPanel) -> (NSApplication.ModalResponse, URL?))? = nil
    ) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        panel.directoryURL = settings.resolvedOutputDirectoryURL()

        if let runner {
            let (response, url) = runner(panel)
            if response == .OK, let url {
                onDirectoryChosen(url)
            }
            return
        }

        NSApp.activate(ignoringOtherApps: true)
        if panel.runModal() == .OK, let url = panel.url {
            onDirectoryChosen(url)
        }
    }
}
