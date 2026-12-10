import AppKit
import AppzFoundation
import AppzHotKey
import AppzUI
import Combine

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: AppzStatusItem?
    private let preferences = DictationPreferences.shared
    private let permissions = DictationPermissions.shared
    private lazy var controller = DictationController(
        preferences: preferences,
        recorder: AudioRecorder(),
        overlay: OverlayController(),
        textInserter: LiveTextInserter(),
        engineFactory: { [weak self] kind in
            guard let self else { return nil }
            return DefaultEngineFactory.makeEngine(kind, geminiModel: preferences.geminiModel)
        },
        hasKey: KeychainStore.hasKey,
        microphoneAuthorization: AudioRecorder.microphoneAuthorization,
        requestMicrophonePermission: AudioRecorder.requestMicrophonePermission,
        openMicrophoneSettings: { [weak self] in self?.permissions.openMicrophoneSettings() }
    )
    private lazy var monitor = AppzShortcutMonitor(log: { DebugLog.write($0) })
    private lazy var settingsWindow = SettingsWindowController(preferences: preferences, permissions: permissions)
    private var hintItem: NSMenuItem?
    private var toggleItem: NSMenuItem?
    private var cancelItem: NSMenuItem?
    private var cancellables = Set<AnyCancellable>()
    private var didPromptAccessibility = false

    func applicationDidFinishLaunching(_: Notification) {
        NSSetUncaughtExceptionHandler { exception in
            let trace = exception.callStackSymbols.prefix(12).joined(separator: "\n")
            DebugLog.write("UNCAUGHT \(exception.name.rawValue): \(exception.reason ?? "-")\n\(trace)")
        }
        let accessibility = AppzShortcutMonitor.accessibilityGranted()
        DebugLog.write("launch ax=\(accessibility) bundle=\(Bundle.main.bundleIdentifier ?? "?")")
        NSApp.setActivationPolicy(.accessory)
        setUpStatusItem()
        configureMonitor()
        observeActivation()
        bindPreferences()
        observeController()
        requestPermissionsIfNeeded()
    }

    /// Nối phím tắt vào controller và bật event tap.
    private func configureMonitor() {
        monitor.onTap = { [weak self] in
            guard let self, preferences.triggerMode == .toggle, !shouldSuppressStart else { return }
            controller.toggle()
        }
        monitor.onPress = { [weak self] in
            guard let self, preferences.triggerMode == .hold, !shouldSuppressStart else { return }
            controller.begin()
        }
        // Chặn dừng theo cửa sổ Cài đặt sẽ làm bản thu không bao giờ kết thúc: chỉ chặn nhánh bắt đầu.
        monitor.onRelease = { [weak self] in
            guard let self, preferences.triggerMode == .hold else { return }
            controller.end()
        }
        monitor.onCancel = { [weak self] in self?.controller.cancel() }
        monitor.isBusy = { [weak self] in
            guard let self else { return false }
            return controller.state != .idle
        }
        // Giữ phím tắt rồi bấm phím khác (⌥+Delete) là tổ hợp, không phải giữ để nói.
        monitor.onChord = { [weak self] in
            guard let self, preferences.triggerMode == .hold else { return }
            controller.cancel()
        }
        monitor.update(shortcut: preferences.hotkey)
        monitor.start()
        DebugLog.write("event tap mode=\(monitor.tapMode) monitoring=\(monitor.isMonitoring)")
        if !monitor.isMonitoring {
            DebugLog.write("event tap did not start; hint shows accessibility state")
        }
        refreshStatusItem()
    }

    /// User cấp/thu quyền trong lúc app đang chạy: làm mới gợi ý để không phải khởi động lại.
    private func observeActivation() {
        NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                Task { @MainActor in self?.refreshPermissionState() }
            }
            .store(in: &cancellables)
    }

    private func bindPreferences() {
        preferences.$triggerMode
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                Task { @MainActor in self?.refreshStatusItem() }
            }
            .store(in: &cancellables)

        preferences.$hotkey
            .receive(on: DispatchQueue.main)
            .sink { [weak self] shortcut in
                Task { @MainActor in
                    self?.monitor.update(shortcut: shortcut)
                    self?.refreshStatusItem()
                }
            }
            .store(in: &cancellables)
    }

    /// Icon, dòng đầu menu và tooltip phải luôn khớp trạng thái thật của controller.
    private func observeController() {
        controller.$state
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                Task { @MainActor in self?.refreshStatusItem() }
            }
            .store(in: &cancellables)
    }

    /// Cửa sổ Cài đặt đang là key window: user đang ghi phím tắt mới nên bỏ qua lần BẮT ĐẦU thu.
    /// Dictation-Z chỉ có một cửa sổ thật (Cài đặt) và controller của nó là delegate, nên so sánh
    /// danh tính thay vì dò kiểu contentView.
    private var isSettingsWindowKey: Bool {
        guard let keyWindow = NSApp.keyWindow else { return false }
        return (keyWindow.delegate as AnyObject?) === settingsWindow
    }

    /// Chỉ chặn nhánh BẮT ĐẦU thu khi cửa sổ Cài đặt đang mở/ghi phím tắt; nhánh dừng luôn đi qua
    /// để bản thu không bị treo khi user mở Cài đặt giữa chừng.
    private var shouldSuppressStart: Bool {
        isSettingsWindowKey && controller.state == .idle
    }

    func applicationWillTerminate(_: Notification) {
        DebugLog.write("terminate")
        // Huỷ bản thu đang chạy trước khi tháo event tap để nhả micro ngay.
        controller.cancel()
        monitor.stop()
        DebugLog.flushSync()
    }

    // MARK: - Menu bar

    private func setUpStatusItem() {
        let item = AppzStatusItem()
        // Icon/màu/tooltip do refreshStatusItem() quyết định theo state + quyền Accessibility.

        let menu = NSMenu()
        menu.minimumWidth = AppzPanelMetrics.statusMenuMinimumWidth
        menu.delegate = self
        let title = NSMenuItem(title: hintText, action: nil, keyEquivalent: "")
        title.isEnabled = false
        hintItem = title
        menu.addItem(title)
        menu.addItem(.separator())

        let toggle = NSMenuItem(title: "Bắt đầu thu", action: #selector(toggleRecording), keyEquivalent: "")
        toggleItem = toggle
        menu.addItem(toggle)
        // Huỷ chỉ có nghĩa khi đang thu/đang xử lý: item ẩn lúc rảnh thay vì bắt user đoán.
        let cancel = NSMenuItem(title: "Huỷ bản thu", action: #selector(cancelRecording), keyEquivalent: "")
        cancelItem = cancel
        menu.addItem(cancel)
        menu.addItem(NSMenuItem(title: "Cài đặt", action: #selector(openSettings), keyEquivalent: ","))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quyền Accessibility", action: #selector(openAccessibility), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "Thoát Dictation-Z", action: #selector(quit), keyEquivalent: "q"))

        for menuItem in menu.items where menuItem.action != nil {
            menuItem.target = self
        }
        item.setMenu(menu)
        statusItem = item
        refreshStatusItem()
    }

    @objc private func toggleRecording() {
        controller.toggle()
    }

    @objc private func cancelRecording() {
        controller.cancel()
    }

    @objc private func openSettings() {
        settingsWindow.show()
    }

    @objc private func openAccessibility() {
        permissions.openAccessibilitySettings()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    // MARK: - Permissions

    private func requestPermissionsIfNeeded() {
        Task {
            _ = await AudioRecorder.requestMicrophonePermission()
            _ = await DictationPermissionMapping.requestSpeechPermission()
        }

        guard !AppzShortcutMonitor.accessibilityGranted(), !didPromptAccessibility else { return }
        didPromptAccessibility = true
        AppzShortcutMonitor.promptAccessibility()
    }
}

// MARK: - Menu bar state

private extension AppDelegate {
    var hintText: String {
        let key = hotkeyLabel
        switch preferences.triggerMode {
        case .toggle: return "\(key): bấm để bắt đầu · bấm lần nữa để dừng"
        case .hold: return "\(key): giữ để nói · thả để chèn"
        }
    }

    var hotkeyLabel: String {
        preferences.hotkey?.displayString ?? "Chưa gán phím tắt"
    }

    /// Toàn bộ thứ hiển thị trên menu bar cho trạng thái hiện tại của controller.
    /// Mỗi trạng thái có icon riêng (không chỉ khác màu) và câu mô tả riêng cho VoiceOver.
    func statusDisplay() -> StatusDisplay {
        var display = StatusDisplay(
            symbol: "mic.fill",
            accessibilityDescription: "Dictation-Z — sẵn sàng",
            tint: nil,
            header: hintText,
            toggleTitle: "Bắt đầu thu",
            toggleEnabled: true,
            cancelTitle: nil
        )
        if controller.state == .recording {
            display.symbol = "record.circle.fill"
            display.accessibilityDescription = "Dictation-Z — đang nghe"
            display.tint = .systemRed
            display.header = "Đang nghe…"
            display.toggleTitle = "Dừng và chèn"
            display.cancelTitle = "Huỷ bản thu"
        } else if controller.state == .processing {
            display.symbol = "hourglass"
            display.accessibilityDescription = "Dictation-Z — đang xử lý"
            display.tint = .systemOrange
            display.header = "Đang xử lý…"
            display.toggleTitle = "Đang xử lý…"
            display.toggleEnabled = false
        } else if !AppzShortcutMonitor.accessibilityGranted() {
            display.symbol = "exclamationmark.triangle.fill"
            display.accessibilityDescription = "Dictation-Z — cần quyền Accessibility"
            display.tint = .systemOrange
            display.header = "⚠️ Cấp Accessibility để dùng \(hotkeyLabel)"
            display.toggleTitle = "Cần quyền Accessibility để bắt đầu"
            display.toggleEnabled = false
        }
        return display
    }

    /// Cập nhật icon, tooltip, dòng đầu menu và item bật/tắt theo trạng thái thật.
    func refreshStatusItem() {
        let display = statusDisplay()
        if let button = statusItem?.button {
            let image = NSImage(
                systemSymbolName: display.symbol,
                accessibilityDescription: display.accessibilityDescription
            )
            image?.isTemplate = true
            button.image = image
            button.contentTintColor = display.tint
            // Máy không có SF Symbol thì hiện chữ để icon không bị trống.
            button.title = image == nil ? "DZ" : ""
            button.toolTip = "Dictation-Z — \(display.header)"
            button.setAccessibilityLabel(display.accessibilityDescription)
        }
        hintItem?.title = display.header
        toggleItem?.title = display.toggleTitle
        toggleItem?.isEnabled = display.toggleEnabled
        cancelItem?.title = display.cancelTitle ?? "Huỷ bản thu"
        cancelItem?.isHidden = display.cancelTitle == nil
        cancelItem?.isEnabled = display.cancelTitle != nil
    }
}

/// Trạng thái hiển thị trên menu bar (icon, mô tả a11y, màu, dòng đầu menu, item thu/huỷ).
private struct StatusDisplay {
    var symbol: String
    var accessibilityDescription: String
    var tint: NSColor?
    var header: String
    var toggleTitle: String
    var toggleEnabled: Bool
    /// `nil` = đang rảnh nên không có gì để huỷ.
    var cancelTitle: String?
}

// MARK: - Menu delegate & permissions

/// Không đánh dấu `private` cho extension này: `menuWillOpen` là witness của protocol nội bộ
/// `NSMenuDelegate`, các helper còn lại tự khai báo `private`.
extension AppDelegate {
    /// App vừa được kích hoạt: làm mới gợi ý quyền và sửa event tap nếu nó chưa ở mức hệ thống
    /// (user vừa cấp Accessibility, hoặc OS đã hạ cấp/xoá tap). Chạy lại ở mọi lần kích hoạt.
    private func refreshPermissionState() {
        refreshStatusItem()
        let granted = AppzShortcutMonitor.accessibilityGranted()
        DebugLog.write("active ax=\(granted) mode=\(monitor.tapMode) monitoring=\(monitor.isMonitoring)")
        guard granted, controller.state == .idle else { return }
        repairTapIfNeeded()
    }

    /// Thay tap dự phòng (`.localMonitorOnly`) bằng tap hệ thống khi đã có quyền.
    private func repairTapIfNeeded() {
        guard !monitor.isMonitoring else { return }
        DebugLog.write("event tap mode=\(monitor.tapMode) is not a system tap: reinstalling")
        monitor.start()
        DebugLog.write("event tap mode=\(monitor.tapMode) monitoring=\(monitor.isMonitoring)")
        refreshStatusItem()
    }

    /// Mở menu là lúc user nhìn gợi ý: cập nhật lại để thấy ngay quyền vừa cấp.
    func menuWillOpen(_: NSMenu) {
        refreshPermissionState()
    }
}
