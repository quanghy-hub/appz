import AppKit
import AppzFoundation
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
    @State private var pendingFolderAction: PendingFolderAction?

    private let home = NSHomeDirectory()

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

    /// Never let the settings sheet grow past the usable screen height.
    private var maxContentHeight: CGFloat {
        (NSScreen.main?.visibleFrame.height ?? 900) - 80
    }

    var body: some View {
        ScrollView {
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
                        Toggle("Mở cùng macOS", isOn: Binding(
                            get: { settings.launchAtLogin },
                            set: { settings.setLaunchAtLogin($0) }
                        ))
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .accessibilityLabel("Mở cùng macOS")
                    }

                    if let launchError = settings.launchAtLoginError {
                        launchAtLoginErrorRow(launchError)
                    }
                }

                FolderRootsCard(
                    settings: settings,
                    folderFeedback: $folderFeedback,
                    pendingFolderAction: $pendingFolderAction,
                    home: home
                )

                AppzSettingsCard(title: "Terminal", icon: "terminal") {
                    AppzSettingsRow(title: "⌘V dán ảnh cho CLI", subtitle: "Zentty, Terminal: clipboard chỉ có ảnh thì gửi ⌃V") {
                        Toggle("⌘V dán ảnh cho CLI", isOn: $settings.smartPasteEnabled)
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .accessibilityLabel("⌘V dán ảnh cho CLI")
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
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(
            minWidth: 440,
            idealWidth: 480,
            maxWidth: .infinity,
            minHeight: 320,
            maxHeight: .infinity
        )
        .frame(maxHeight: maxContentHeight)
        .onAppear { refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refresh()
        }
        .confirmationDialog(
            pendingFolderAction?.title ?? "",
            isPresented: Binding(
                get: { pendingFolderAction != nil },
                set: { presented in
                    if !presented {
                        pendingFolderAction = nil
                    }
                }
            ),
            titleVisibility: .visible,
            presenting: pendingFolderAction
        ) { action in
            switch action {
            case let .remove(root):
                Button("Xoá", role: .destructive) {
                    settings.removeFolderRoot(root)
                    folderFeedback = "Đã xoá thư mục \(folderTitle(root))."
                    pendingFolderAction = nil
                }
            case .reset:
                Button("Khôi phục", role: .destructive) {
                    settings.resetFolderRoots()
                    folderFeedback = "Đã khôi phục thư mục mặc định."
                    pendingFolderAction = nil
                }
            }
            Button("Huỷ", role: .cancel) {
                pendingFolderAction = nil
            }
        } message: { action in
            Text(action.message)
        }
    }

    private func launchAtLoginErrorRow(_ launchError: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.red)
            VStack(alignment: .leading, spacing: 4) {
                Text(launchError)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Mở cài đặt Đăng nhập…") {
                    LaunchAtLoginManager.shared.openSystemLoginItemsSettings()
                }
                .font(.caption)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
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
        settings.refreshLaunchAtLogin()
    }
}

private struct FolderRootsCard: View {
    @ObservedObject var settings: SeekSettings
    @Binding var folderFeedback: String?
    @Binding var pendingFolderAction: PendingFolderAction?
    let home: String

    var body: some View {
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
                            Text(folderTitle(root))
                                .font(.system(size: 12, weight: .medium))
                                .foregroundColor(.primary)
                                .lineLimit(1)
                            Text(abbreviatedParentPath(of: root, home: home))
                                .font(.system(size: 10))
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }

                        Spacer(minLength: 16)

                        Button {
                            pendingFolderAction = .remove(root)
                        } label: {
                            Image(systemName: "trash")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                                .frame(width: 24, height: 24)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help("Xoá thư mục")
                        .accessibilityLabel("Xoá thư mục \(folderTitle(root))")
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
                    pendingFolderAction = .reset
                }
                .accessibilityLabel("Khôi phục thư mục mặc định")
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
                folderFeedback = "Đã thêm thư mục \(folderTitle(url.standardized.path))."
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

private func folderTitle(_ root: String) -> String {
    let name = URL(fileURLWithPath: root).lastPathComponent
    return name.isEmpty ? root : name
}

private enum PendingFolderAction {
    case remove(String)
    case reset

    var title: String {
        switch self {
        case .remove:
            "Xoá thư mục?"
        case .reset:
            "Khôi phục thư mục mặc định?"
        }
    }

    var message: String {
        switch self {
        case .remove:
            "Thư mục này sẽ không còn được tìm kiếm. Bạn có thể thêm lại sau."
        case .reset:
            "Danh sách hiện tại sẽ được thay bằng các thư mục mặc định."
        }
    }
}
