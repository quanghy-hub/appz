import AppKit
import AppzUI
import SwiftUI

// MARK: - Compact onboarding card

/// Compact card shown at the top of the menu when a required permission is missing.
/// Optional permissions are surfaced next to the feature they gate (browser tabs / per-app volume), not here.
struct PermissionOnboardingView: View {
    @ObservedObject var manager: PermissionManager

    var body: some View {
        if !manager.missingRequired.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .accessibilityHidden(true)
                    Text("Cần quyền truy cập")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Button("Kiểm tra lại") {
                        manager.recheck()
                    }
                    .controlSize(.small)
                }

                ForEach(manager.missingRequired) { permission in
                    PermissionRow(manager: manager, permission: permission, compact: true)
                }
            }
            .padding(10)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.orange.opacity(0.10))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(Color.orange.opacity(0.30), lineWidth: 1)
            )
        }
    }
}

// MARK: - Full matrix

/// Full permission matrix for the standalone Permissions window: all applicable permissions, current status,
/// why it is needed, an explicit request button, a deep link, and a re-check button.
struct PermissionMatrixView: View {
    @ObservedObject var manager: PermissionManager

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Quyền của Monitor-Z")
                            .font(.title3.weight(.bold))
                        Text(
                            "Quá trình kiểm tra trước không hiển thị hộp thoại. Monitor-Z chỉ hỏi hệ thống khi bạn bấm Yêu cầu."
                        )
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                    Button("Kiểm tra lại") {
                        manager.recheck()
                    }
                    .controlSize(.small)
                }

                ForEach(MonitorPermission.allCases) { permission in
                    PermissionRow(manager: manager, permission: permission, compact: false)
                }

                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "info.circle")
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    Text(
                        "Apple Events dùng NSAppleEventsUsageDescription; các tap Core Audio dùng NSAudioCaptureUsageDescription. Cả hai hộp thoại đều xuất hiện trong Cài đặt hệ thống → Quyền riêng tư & Bảo mật."
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(18)
        }
        .frame(
            minWidth: AppzPanelMetrics.permissionWindowWidth,
            minHeight: PermissionWindowMetrics.minContentHeight
        )
    }
}

// MARK: - Shared row

private struct PermissionRow: View {
    @ObservedObject var manager: PermissionManager
    let permission: MonitorPermission
    let compact: Bool

    private var status: MonitorPermissionStatus {
        manager.status(for: permission)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: permission.systemImage)
                    .foregroundStyle(status.isGranted ? Color.green : Color.orange)
                    .frame(width: 18)
                    .accessibilityHidden(true)

                Text(permission.title)
                    .font(compact ? .subheadline.weight(.semibold) : .callout.weight(.semibold))

                if !compact {
                    PermissionKindBadge(isRequired: permission.isRequired)
                }

                Spacer()

                PermissionStatusBadge(status: status)
            }

            Text(permission.explanation)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if !status.isGranted {
                HStack(spacing: 8) {
                    if permission.canRequestFromApp {
                        Button("Yêu cầu quyền") {
                            manager.request(permission)
                        }
                        .controlSize(.small)
                    }

                    Button("Mở Cài đặt hệ thống") {
                        manager.openSettings(for: permission)
                    }
                    .controlSize(.small)

                    if !permission.canRequestFromApp {
                        Text("macOS sẽ tự hỏi trong lần sử dụng đầu tiên.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .padding(compact ? 8 : 10)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(status.isGranted ? Color.green.opacity(0.25) : Color.orange.opacity(0.20), lineWidth: 1)
        )
    }
}

/// Required / Optional pill.
private struct PermissionKindBadge: View {
    let isRequired: Bool

    var body: some View {
        let tint = isRequired ? Color.orange : Color.secondary
        Text(isRequired ? "Bắt buộc" : "Tuỳ chọn")
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(tint)
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .background(Capsule().fill(tint.opacity(0.15)))
    }
}

/// Single status badge: icon + text, always at full contrast (never `.secondary`).
private struct PermissionStatusBadge: View {
    let status: MonitorPermissionStatus

    private var tint: Color {
        status.isGranted ? .green : .orange
    }

    private var systemImage: String {
        status.isGranted ? "checkmark.circle.fill" : "exclamationmark.circle.fill"
    }

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: systemImage)
                .accessibilityHidden(true)
            Text(status.displayName)
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(tint)
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(Capsule().fill(tint.opacity(0.12)))
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Feature-level degradation notices

/// Shown below the mixer when Apple Events is missing. The mixer rows are also disabled (one seam:
/// `PermissionManager.isBrowserAudioAvailable`) so no AppleScript is attempted per slider tick.
struct BrowserAudioPermissionNotice: View {
    @ObservedObject var manager: PermissionManager

    var body: some View {
        if !manager.isBrowserAudioAvailable {
            PermissionNotice(
                title: "Âm lượng tab trình duyệt đang tắt",
                message: MonitorPermission.appleEvents.degradedExplanation,
                systemImage: MonitorPermission.appleEvents.systemImage,
                status: manager.status(for: .appleEvents),
                onRequest: { manager.request(.appleEvents) },
                onOpenSettings: { manager.openSettings(for: .appleEvents) }
            )
        }
    }
}

/// Shown below the mixer only when macOS has explicitly denied System Audio Recording. The public API has no
/// prompt, so `.notDetermined` keeps the mixer enabled and lets the first capture show the system prompt.
struct ProcessAudioPermissionNotice: View {
    @ObservedObject var manager: PermissionManager

    var body: some View {
        if !manager.isProcessAudioAvailable {
            PermissionNotice(
                title: "Âm lượng từng ứng dụng bị hạn chế",
                message: MonitorPermission.audioCapture.degradedExplanation,
                systemImage: MonitorPermission.audioCapture.systemImage,
                status: manager.status(for: .audioCapture),
                onRequest: nil,
                onOpenSettings: { manager.openSettings(for: .audioCapture) }
            )
        }
    }
}

private struct PermissionNotice: View {
    let title: String
    let message: String
    let systemImage: String
    let status: MonitorPermissionStatus
    let onRequest: (() -> Void)?
    let onOpenSettings: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: systemImage)
                    .foregroundStyle(.orange)
                    .accessibilityHidden(true)
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Spacer()
                PermissionStatusBadge(status: status)
            }

            Text(message)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 8) {
                if let onRequest {
                    Button("Yêu cầu quyền", action: onRequest)
                        .controlSize(.small)
                }
                Button("Mở Cài đặt hệ thống", action: onOpenSettings)
                    .controlSize(.small)
            }
        }
        .padding(8)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.orange.opacity(0.08))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(Color.orange.opacity(0.20), lineWidth: 1)
        )
    }
}

// MARK: - Standalone Permissions window

private enum PermissionWindowMetrics {
    static let minContentHeight: CGFloat = 360
}

@MainActor
final class PermissionOnboardingWindowController: NSWindowController, NSWindowDelegate {
    private static var activeControllers: [ObjectIdentifier: PermissionOnboardingWindowController] = [:]
    private let manager: PermissionManager

    init(manager: PermissionManager) {
        self.manager = manager

        let hostingController = NSHostingController(rootView: PermissionMatrixView(manager: manager))
        let window = NSWindow(
            contentRect: NSRect(
                x: 0,
                y: 0,
                width: AppzPanelMetrics.permissionWindowWidth,
                height: AppzPanelMetrics.permissionWindowHeight
            ),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Quyền của Monitor-Z"
        window.isReleasedWhenClosed = false
        window.level = .floating
        window.contentViewController = hostingController
        window.contentMinSize = NSSize(
            width: AppzPanelMetrics.permissionWindowWidth,
            height: PermissionWindowMetrics.minContentHeight
        )
        window.center()

        super.init(window: window)
        window.delegate = self
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func show() {
        manager.startMonitoring(interval: 0.8)
        showWindow(nil)
        window?.center()
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    static func show(manager: PermissionManager) {
        let key = ObjectIdentifier(manager)
        if let existing = activeControllers[key] {
            existing.show()
            return
        }

        let controller = PermissionOnboardingWindowController(manager: manager)
        activeControllers[key] = controller
        controller.show()
    }

    func windowWillClose(_: Notification) {
        manager.recheck()
        manager.stopMonitoring()
        Self.activeControllers.removeValue(forKey: ObjectIdentifier(manager))
    }
}
