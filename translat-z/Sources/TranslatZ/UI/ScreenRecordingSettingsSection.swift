import AppKit
import AppzUI
import SwiftUI

struct ScreenRecordingSettingsSection: View {
    @ObservedObject var settings: ScreenRecordingSettings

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

                    Button(action: chooseOutputDirectory) {
                        Text("Choose...")
                            .font(.system(size: 11))
                    }
                    .controlSize(.small)
                }
            }

            AppzSettingsDivider()

            ShortcutSettingRow(
                title: "Record window:",
                subtitle: "Toggle window recording",
                icon: "video.badge.waveform",
                text: $settings.windowShortcutText,
                shortcut: settings.windowShortcut
            )
        }
    }

    private var displayFolderPath: String {
        if settings.outputDirectoryPath.isEmpty {
            return "Downloads"
        }
        return (settings.outputDirectoryPath as NSString).lastPathComponent
    }

    private func chooseOutputDirectory() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        panel.directoryURL = settings.resolvedOutputDirectoryURL()

        if panel.runModal() == .OK, let url = panel.url {
            settings.outputDirectoryPath = url.path
        }
    }
}
