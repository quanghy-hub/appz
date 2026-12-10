import AppKit
import AppzFoundation
import AppzHotKey
import AppzHub
import AppzPermissions
import AppzUI
import SwiftUI

/// Sections of the Seek settings sidebar, mirroring the cards the single scroll used to show.
private enum SettingsSection: String, CaseIterable {
    case shortcut
    case general
    case folders
    case terminal
    case about

    var title: String {
        switch self {
        case .shortcut:
            "Phím tắt"
        case .general:
            "Chung"
        case .folders:
            "Thư mục tìm kiếm"
        case .terminal:
            "Terminal"
        case .about:
            "Giới thiệu"
        }
    }

    var subtitle: String {
        switch self {
        case .shortcut:
            "Mở thanh tìm kiếm"
        case .general:
            "Mở cùng macOS"
        case .folders:
            "Thư mục được tìm kiếm"
        case .terminal:
            "Dán ảnh cho CLI"
        case .about:
            "Phiên bản và dự án"
        }
    }

    var icon: String {
        switch self {
        case .shortcut:
            "keyboard"
        case .general:
            "gearshape"
        case .folders:
            "folder"
        case .terminal:
            "terminal"
        case .about:
            "info.circle"
        }
    }
}

struct SettingsView: View {
    @ObservedObject var settings: SeekSettings
    @ObservedObject var permissionCoordinator: PermissionCoordinator
    let hotKeyController: SeekHotKeyController
    @State private var errorText: String?
    @State private var spotlightConflict = false
    @State private var folderFeedback: String?
    @State private var pendingFolderAction: PendingFolderAction?
    @State private var selection: SettingsSection? = .shortcut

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

    var body: some View {
        AppzSettingsSplitLayout {
            AppzSettingsSidebarList(items: SettingsSection.allCases, selection: $selection) { section in
                AppzSettingsSidebarRow(title: section.title, subtitle: section.subtitle, icon: section.icon)
            }
        } detail: {
            switch selection ?? .shortcut {
            case .shortcut:
                shortcutSection
            case .general:
                generalSection
            case .folders:
                foldersSection
            case .terminal:
                terminalSection
            case .about:
                aboutSection
            }
        }
        // Same sizing contract as the other apps: the window (frame) minimum is the shared
        // settings minimum, so the root demands no height of its own — `AppzSettingsWindowController`
        // owns the frame and the split layout scrolls its detail column.
        .frame(
            minWidth: AppzPanelMetrics.standardSettingsMinWidth,
            idealWidth: AppzPanelMetrics.standardSettingsWidth,
            maxWidth: .infinity
        )
        .frame(
            minHeight: 0,
            idealHeight: AppzPanelMetrics.standardSettingsHeight,
            maxHeight: .infinity
        )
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

    @ViewBuilder
    private var shortcutSection: some View {
        AppzSettingsDetailHeader(title: "Phím tắt", subtitle: "Phím tắt mở thanh tìm kiếm.")
        AppzSettingsCard(title: "Phím tắt", icon: "keyboard") {
            AppzSettingsRow(title: "Mở thanh tìm kiếm", subtitle: "Bấm để gán · Esc huỷ") {
                AppzShortcutRecorderField(shortcut: shortcutBinding)
            }

            if let errorText {
                Text(errorText)
                    .font(AppzSettingsMetrics.captionFont)
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, AppzSettingsMetrics.rowSpacing)
            }

            if spotlightConflict {
                spotlightBanner
                    .padding(.vertical, AppzSettingsMetrics.rowSpacing)
            }
        }
    }

    @ViewBuilder
    private var generalSection: some View {
        AppzSettingsDetailHeader(title: "Chung", subtitle: "Hành vi khởi động của Seek.")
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
    }

    @ViewBuilder
    private var foldersSection: some View {
        AppzSettingsDetailHeader(title: "Thư mục tìm kiếm", subtitle: "Các thư mục được quét khi gõ “/”.")
        FolderRootsCard(
            settings: settings,
            folderFeedback: $folderFeedback,
            pendingFolderAction: $pendingFolderAction,
            home: home
        )
    }

    @ViewBuilder
    private var terminalSection: some View {
        AppzSettingsDetailHeader(title: "Terminal", subtitle: "Dán trong terminal và CLI.")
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
    }

    @ViewBuilder
    private var aboutSection: some View {
        AppzSettingsDetailHeader(title: "Giới thiệu", subtitle: "Thông tin phiên bản và liên kết dự án.")
        AppzAboutCard(
            metadata: AppMetadata.current(),
            owner: "quanghy-hub",
            repo: "appz",
            tagPrefix: "seek-"
        )
    }

    private func launchAtLoginErrorRow(_ launchError: String) -> some View {
        HStack(alignment: .top, spacing: AppzSettingsMetrics.rowSpacing) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.red)
            VStack(alignment: .leading, spacing: AppzSettingsMetrics.rowSpacing) {
                Text(launchError)
                    .font(AppzSettingsMetrics.captionFont)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Mở cài đặt Đăng nhập…") {
                    LaunchAtLoginManager.shared.openSystemLoginItemsSettings()
                }
                .font(AppzSettingsMetrics.captionFont)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, AppzSettingsMetrics.rowSpacing)
    }

    private var spotlightBanner: some View {
        HStack(alignment: .top, spacing: AppzSettingsMetrics.rowSpacing) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: AppzSettingsMetrics.rowSpacing) {
                Text("Spotlight đang giữ ⌘ Space. Tắt nó ở System Settings › Bàn phím › Phím tắt bàn phím › Spotlight.")
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: AppzSettingsMetrics.rowSpacing) {
                    Button("Mở cài đặt Bàn phím") {
                        SpotlightConflict.openKeyboardShortcutsSettings()
                    }
                    Button("Kiểm tra lại") {
                        refresh()
                    }
                }
            }
        }
        .padding(AppzSettingsMetrics.rowSpacing)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: AppzSettingsMetrics.cardCornerRadius, style: .continuous)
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
                    .font(AppzSettingsMetrics.subtitleFont)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, AppzSettingsMetrics.rowSpacing)
                AppzSettingsDivider()
            } else {
                ForEach(settings.folderRoots, id: \.self) { root in
                    HStack(spacing: AppzSettingsMetrics.rowSpacing) {
                        VStack(alignment: .leading, spacing: AppzSettingsMetrics.rowSpacing / 4) {
                            Text(folderTitle(root))
                                .font(AppzSettingsMetrics.rowTitleFont)
                                .foregroundColor(.primary)
                                .lineLimit(1)
                            Text(abbreviatedParentPath(of: root, home: home))
                                .font(AppzSettingsMetrics.rowSubtitleFont)
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }

                        Spacer(minLength: AppzSettingsMetrics.detailPadding)

                        Button {
                            pendingFolderAction = .remove(root)
                        } label: {
                            Image(systemName: "trash")
                                .font(AppzSettingsMetrics.subtitleFont)
                                .foregroundStyle(.secondary)
                                .frame(width: PanelGeometry.copyButtonSize, height: PanelGeometry.copyButtonSize)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help("Xoá thư mục")
                        .accessibilityLabel("Xoá thư mục \(folderTitle(root))")
                    }
                    .padding(.vertical, AppzSettingsMetrics.rowSpacing)

                    AppzSettingsDivider()
                }
            }

            HStack(spacing: AppzSettingsMetrics.rowSpacing) {
                Button("Thêm thư mục…") {
                    addFolder()
                }
                Button("Khôi phục mặc định") {
                    pendingFolderAction = .reset
                }
                .accessibilityLabel("Khôi phục thư mục mặc định")
                Spacer()
            }
            .padding(.vertical, AppzSettingsMetrics.rowSpacing)

            if let folderFeedback {
                Text(folderFeedback)
                    .font(AppzSettingsMetrics.captionFont)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, AppzSettingsMetrics.rowSpacing)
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
