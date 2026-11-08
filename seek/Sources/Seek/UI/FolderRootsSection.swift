import AppKit
import AppzUI
import SwiftUI

// MARK: - Live NSOpenPanel picker

struct NSOpenPanelFolderPicker: FolderPicker {
    weak var window: NSWindow?

    @MainActor func pick(completion: @escaping @MainActor ([URL]) -> Void) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.canCreateDirectories = false
        panel.prompt = "Thêm"

        if let window {
            panel.beginSheetModal(for: window) { @MainActor response in
                completion(response == .OK ? panel.urls : [])
            }
        } else {
            let response = panel.runModal()
            completion(response == .OK ? panel.urls : [])
        }
    }
}

// MARK: - FolderRootsSection

struct FolderRootsSection: View {
    @ObservedObject var settings: SeekSettings
    var folderPicker: FolderPicker
    var home: String
    var fileExistsAsDirectory: (String) -> Bool

    @State private var statusText: String?

    init(
        settings: SeekSettings,
        folderPicker: FolderPicker,
        home: String = NSHomeDirectory(),
        fileExistsAsDirectory: ((String) -> Bool)? = nil
    ) {
        _settings = ObservedObject(wrappedValue: settings)
        self.folderPicker = folderPicker
        self.home = home
        self.fileExistsAsDirectory = fileExistsAsDirectory ?? { path in
            var isDir: ObjCBool = false
            return FileManager.default.fileExists(atPath: path, isDirectory: &isDir) && isDir.boolValue
        }
    }

    var body: some View {
        AppzSettingsCard(title: "Thư mục tìm kiếm (gõ /)", icon: "folder") {
            Text(
                "Gõ / rồi tên thư mục trong ô tìm kiếm. Thư mục ẩn và thư mục nhiễu (node_modules, .git, build…) bị bỏ qua."
            )
            .font(.caption)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.bottom, 4)

            ForEach(settings.folderRoots, id: \.self) { root in
                folderRootRow(root: root)
            }

            HStack(spacing: 8) {
                Button("Thêm thư mục…") {
                    addFolders()
                }

                Button("Mặc định") {
                    settings.resetFolderRoots()
                    statusText = nil
                }
            }
            .padding(.top, 4)

            if let statusText {
                Text(statusText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 2)
            }
        }
    }

    @ViewBuilder
    private func folderRootRow(root: String) -> some View {
        let exists = fileExistsAsDirectory(root)
        let label = abbreviatedParentPath(of: root, home: home)
        HStack {
            Text(exists ? label : "\(label) (không tồn tại)")
                .foregroundStyle(exists ? .primary : .secondary)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button(
                action: {
                    settings.removeFolderRoot(root)
                    statusText = nil
                },
                label: { Image(systemName: "minus.circle") }
            )
            .buttonStyle(.plain)
            .help("Bỏ thư mục này")
        }
        .padding(.vertical, 2)
    }

    private func addFolders() {
        folderPicker.pick { urls in
            guard !urls.isEmpty else { return }
            let changes = urls.map { settings.addFolderRoot($0) }
            statusText = FolderRootsPresenter.message(for: changes, home: home)
        }
    }
}
