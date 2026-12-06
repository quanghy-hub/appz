import AppKit
import AppzHotKey
import AppzHub
import AppzPermissions
import AppzUI
import SwiftUI

struct SettingsView: View {
    @ObservedObject var settings: SeekSettings
    @ObservedObject var permissionCoordinator: PermissionCoordinator
    let hotKeyController: SeekHotKeyController
    @State private var errorText: String?
    @State private var spotlightConflict = false
    @State private var folderFeedback: String?

    init(settings: SeekSettings, hotKeyController: SeekHotKeyController, permissionCoordinator: PermissionCoordinator) {
        _settings = ObservedObject(wrappedValue: settings)
        _permissionCoordinator = ObservedObject(wrappedValue: permissionCoordinator)
        self.hotKeyController = hotKeyController
    }

    private var accessibilityGranted: Bool {
        permissionCoordinator.isGranted(for: PermissionManager.accessibilityItem)
    }

    private var shortcutBinding: Binding<AppzShortcut?> {
        Binding(
            get: { settings.shortcut },
            set: { newValue in
                if hotKeyController.apply(newValue) {
                    settings.shortcut = newValue
                    errorText = nil
                } else {
                    errorText = hotKeyController.lastError
                }
                refresh()
            }
        )
    }

    var body: some View {
        VStack(spacing: 16) {
            AppzSettingsCard(title: "Phím tắt", icon: "keyboard") {
                AppzSettingsRow(title: "Mở thanh tìm kiếm", subtitle: "Bấm để gán · Esc huỷ") {
                    AppzShortcutRecorderField(shortcut: shortcutBinding)
                }

                if let errorText {
                    Text(errorText)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 4)
                }

                if spotlightConflict {
                    spotlightBanner
                        .padding(.vertical, 6)
                }
            }

            AppzSettingsCard(title: "Chung", icon: "gearshape") {
                AppzSettingsRow(title: "Mở cùng macOS", subtitle: "Tự chạy Seek khi đăng nhập") {
                    Toggle("", isOn: Binding(
                        get: { settings.launchAtLogin },
                        set: { settings.launchAtLogin = $0 }
                    ))
                    .labelsHidden()
                    .toggleStyle(.switch)
                }
            }

            AppzSettingsCard(title: "Thư mục tìm kiếm", icon: "folder") {
                if settings.folderRoots.isEmpty {
                    Text("Chưa có thư mục nào.")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 7)
                    AppzSettingsDivider()
                } else {
                    ForEach(settings.folderRoots, id: \.self) { root in
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(abbreviatedParentPath(of: root, home: NSHomeDirectory()))
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundColor(.primary)
                                Text(root)
                                    .font(.system(size: 10))
                                    .foregroundColor(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }

                            Spacer(minLength: 16)

                            Button {
                                settings.removeFolderRoot(root)
                                folderFeedback = nil
                            } label: {
                                Image(systemName: "trash")
                                    .font(.system(size: 12))
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            .help("Xoá thư mục")
                        }
                        .padding(.vertical, 7)

                        AppzSettingsDivider()
                    }
                }

                HStack(spacing: 8) {
                    Button("Thêm thư mục…") {
                        addFolder()
                    }
                    Button("Khôi phục mặc định") {
                        settings.resetFolderRoots()
                        folderFeedback = nil
                    }
                    Spacer()
                }
                .padding(.vertical, 7)

                if let folderFeedback {
                    Text(folderFeedback)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 4)
                }
            }

            AppzSettingsCard(title: "Terminal", icon: "terminal") {
                AppzSettingsRow(title: "⌘V dán ảnh cho CLI", subtitle: "Zentty, Terminal: clipboard chỉ có ảnh thì gửi ⌃V") {
                    Toggle("", isOn: $settings.smartPasteEnabled)
                        .labelsHidden()
                        .toggleStyle(.switch)
                }

                AppzSettingsRow(
                    title: "Quyền Trợ năng",
                    subtitle: accessibilityGranted ? "Đã cấp: ⌘V hoạt động" : "Chưa cấp: ⌘V chưa đổi được"
                ) {
                    Button(accessibilityGranted ? "Xem quyền…" : "Cấp quyền…") {
                        AppzPermissionWindowController.show(coordinator: permissionCoordinator)
                    }
                }
            }

            AppzAboutCard(
                metadata: AppMetadata.current(),
                owner: "quanghy-hub",
                repo: "appz",
                tagPrefix: "seek-"
            )
        }
        .padding(20)
        .frame(width: 480)
        .onAppear { refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refresh()
        }
    }

    private var spotlightBanner: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 6) {
                Text("Spotlight đang giữ ⌘ Space. Tắt nó ở System Settings › Bàn phím › Phím tắt bàn phím › Spotlight.")
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button("Mở cài đặt Bàn phím") {
                        SpotlightConflict.openKeyboardShortcutsSettings()
                    }
                    Button("Kiểm tra lại") {
                        refresh()
                    }
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.orange.opacity(0.12))
        )
    }

    private func refresh() {
        spotlightConflict = SpotlightConflict.conflicts(with: settings.shortcut)
    }

    private func addFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        if panel.runModal() == .OK, let url = panel.url {
            let change = settings.addFolderRoot(url)
            switch change {
            case .added:
                folderFeedback = nil
            case .duplicate:
                folderFeedback = "Thư mục này đã có trong danh sách."
            case let .coveredByExisting(root):
                folderFeedback = "Đã nằm trong thư mục gốc \(root)."
            case let .replacedChildren(children):
                folderFeedback = "Đã thay \(children.count) thư mục con."
            case .notADirectory:
                folderFeedback = "Không phải thư mục."
            }
        }
    }
}
