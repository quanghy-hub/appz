import AppzUI
import SwiftUI

// MARK: - Volume formatting (internal so tests can reach it)

/// Converts a volume scalar to an integer percentage (shared `Double.percent`).
/// Uses `.rounded()` so 0.994 → 99, 0.995 → 100; NaN/negative → 0. No upper clamp (2.0 → 200).
func mixerVolumePercent(_ volume: Double) -> Int {
    volume.percent
}

struct AudioMixerSectionView: View {
    @EnvironmentObject var audioMixerVM: AudioMixerViewModel
    @ObservedObject var permissionManager: PermissionManager

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 8) {
                AppzSectionHeader(title: "Bộ trộn âm lượng")

                if audioMixerVM.audioMixerItems.count > Self.maxVisibleRows {
                    Text("\(audioMixerVM.audioMixerItems.count) ứng dụng")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("\(audioMixerVM.audioMixerItems.count) ứng dụng trong danh sách")
                }

                Spacer()

                if audioMixerVM.isAudioMixerRefreshing {
                    ProgressView()
                        .controlSize(.small)
                        .accessibilityLabel("Đang quét ứng dụng đang phát")
                }

                Button {
                    audioMixerVM.refreshAudioMixer()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.caption.weight(.semibold))
                        .frame(width: AppzRowMetrics.hitTarget, height: AppzRowMetrics.hitTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .disabled(audioMixerVM.isAudioMixerRefreshing)
                .help("Quét ứng dụng đang phát")
                .accessibilityLabel("Quét ứng dụng đang phát")
            }

            if audioMixerVM.audioMixerItems.isEmpty {
                emptyState
            } else {
                mixerRows
                    .padding(.horizontal, 12)
                    .padding(.vertical, 12)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(Color(nsColor: .controlBackgroundColor).opacity(0.72))
                    )
            }
        }
        // Keep the volume-commit guard in sync with the permission seam so browser-tab slider ticks are dropped
        // before they reach AppleScript.
        .onAppear {
            audioMixerVM.setBrowserAudioAvailable(permissionManager.isBrowserAudioAvailable)
            audioMixerVM.refreshAudioMixer()
        }
        .onChange(of: permissionManager.isBrowserAudioAvailable) { _, available in
            audioMixerVM.setBrowserAudioAvailable(available)
            // Lazy refresh: tabs were gated out of the scan while unavailable, so rescan once it returns.
            if available {
                audioMixerVM.refreshAudioMixer()
            }
        }
    }

    /// Empty state: status text plus an explicit, labeled scan action (and progress while scanning).
    private var emptyState: some View {
        HStack(spacing: 8) {
            if audioMixerVM.isAudioMixerRefreshing {
                ProgressView()
                    .controlSize(.small)
            }

            Text(audioMixerVM.audioMixerStatus)
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                audioMixerVM.refreshAudioMixer()
            } label: {
                Label("Quét", systemImage: "arrow.clockwise")
            }
            .controlSize(.small)
            .disabled(audioMixerVM.isAudioMixerRefreshing)
            .accessibilityHint("Tìm các ứng dụng đang phát âm thanh")
        }
        .padding(.vertical, 8)
    }

    /// Quá `maxVisibleRows` app thì cuộn trong khung cố định để popup không dài quá màn hình.
    @ViewBuilder
    private var mixerRows: some View {
        let rows = VStack(spacing: AppzRowMetrics.rowSpacing) {
            ForEach(audioMixerVM.audioMixerItems) { item in
                // Rows address their item by id so the volume track always reads the observed collection
                // (passing the struct snapshot meant slider moves never re-rendered the row).
                AudioMixerRow(itemID: item.id, permissionManager: permissionManager)
            }
        }
        if audioMixerVM.audioMixerItems.count > Self.maxVisibleRows {
            ScrollView {
                rows
            }
            .frame(height: Self.scrollHeight)
        } else {
            rows
        }
    }

    private static let maxVisibleRows = 5
    private static let scrollHeight = CGFloat(maxVisibleRows) * (AppzRowMetrics.rowHeight + AppzRowMetrics.rowSpacing)
        - AppzRowMetrics.rowSpacing
}

private struct AudioMixerRow: View {
    @EnvironmentObject var audioMixerVM: AudioMixerViewModel
    let itemID: AudioMixerItem.ID
    @ObservedObject var permissionManager: PermissionManager

    /// Last non-zero volume so the speaker button can restore it after a mute.
    @State private var preMuteVolume: Double?

    var body: some View {
        if let item = liveItem {
            row(for: item)
        }
    }

    /// Always the current version of the item from the observed collection, never a stale snapshot.
    private var liveItem: AudioMixerItem? {
        audioMixerVM.audioMixerItems.first { $0.id == itemID }
    }

    private func row(for item: AudioMixerItem) -> some View {
        let canAdjust = canAdjustVolume(for: item)
        let disabledReason = canAdjust ? nil : disabledReason(for: item)
        return VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                AudioMixerAppIcon(processID: item.processID, bundleIdentifier: item.bundleIdentifier)

                Text(item.displayTitle)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .frame(width: AppzRowMetrics.mixerTitleWidth, alignment: .leading)
                    .help(item.displayTitle)

                VolumeTrack(
                    value: Binding(
                        get: { liveItem?.volume ?? item.volume },
                        set: { audioMixerVM.setAudioVolume($0, for: itemID) }
                    ),
                    range: 0 ... item.maxVolume,
                    label: "Âm lượng của \(item.displayTitle)"
                )
                .help(volumeHelp(for: item))

                Text("\(mixerVolumePercent(item.volume))%")
                    .font(.footnote.weight(.bold).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(width: 42, alignment: .trailing)

                Button {
                    audioMixerVM.setAudioVolume(1, for: itemID, commitImmediately: true)
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.secondary.opacity(item.isDefaultVolume ? 0.35 : 1))
                        .frame(width: AppzRowMetrics.hitTarget, height: AppzRowMetrics.hitTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(item.isDefaultVolume || !canAdjust)
                .help("Đặt lại 100%")
                .accessibilityLabel("Đặt lại âm lượng \(item.displayTitle) về 100 phần trăm")

                Button {
                    toggleMute(for: item)
                } label: {
                    Image(systemName: isMuted(item) ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: AppzRowMetrics.hitTarget, height: AppzRowMetrics.hitTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!canAdjust)
                .help(isMuted(item) ? "Bật tiếng" : "Tắt tiếng")
                .accessibilityLabel(isMuted(item) ? "Bật tiếng \(item.displayTitle)" : "Tắt tiếng \(item.displayTitle)")
            }
            .frame(minHeight: AppzRowMetrics.rowHeight)
            .opacity(canAdjust ? 1 : 0.55)
            .allowsHitTesting(canAdjust)

            if let disabledReason {
                HStack(spacing: 4) {
                    Image(systemName: "lock.fill")
                    Text(disabledReason)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.leading, AppzRowMetrics.appIconSize + 8)
                .allowsHitTesting(false)
            }
        }
    }

    private func isMuted(_ item: AudioMixerItem) -> Bool {
        item.volume <= 0.001
    }

    private func toggleMute(for item: AudioMixerItem) {
        if isMuted(item) {
            audioMixerVM.setAudioVolume(preMuteVolume ?? 1, for: itemID, commitImmediately: true)
        } else {
            preMuteVolume = item.volume
            audioMixerVM.setAudioVolume(0, for: itemID, commitImmediately: true)
        }
    }

    private func canAdjustVolume(for item: AudioMixerItem) -> Bool {
        guard item.canSetVolume else { return false }
        return item.kind != .browserTab || permissionManager.isBrowserAudioAvailable
    }

    private func disabledReason(for item: AudioMixerItem) -> String {
        if !item.canSetVolume {
            return "Ứng dụng này không có điều khiển âm lượng."
        }
        if item.kind == .browserTab, !permissionManager.isBrowserAudioAvailable {
            return "Tab trình duyệt cần quyền Apple Events."
        }
        return "Không có điều khiển âm lượng."
    }

    private func volumeHelp(for item: AudioMixerItem) -> String {
        if item.kind == .browserTab, !permissionManager.isBrowserAudioAvailable {
            return "Âm lượng tab trình duyệt cần quyền Apple Events. Mở cửa sổ Quyền để bật."
        }
        return "Âm lượng của \(item.displayTitle)"
    }
}

/// Native slider keeps keyboard adjustment, a focus ring and a full-size hit target for free.
private struct VolumeTrack: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    let label: String

    var body: some View {
        Slider(value: $value, in: range)
            .tint(.blue)
            .controlSize(.small)
            .accessibilityLabel(label)
            .accessibilityValue("\(mixerVolumePercent(normalizedValue)) phần trăm")
            .frame(minHeight: AppzRowMetrics.hitTarget)
    }

    private var normalizedValue: Double {
        let span = range.upperBound - range.lowerBound
        guard span > 0 else { return 0 }
        return (value - range.lowerBound) / span
    }
}

private struct AudioMixerAppIcon: View {
    let processID: pid_t?
    let bundleIdentifier: String?
    @State private var image: NSImage?

    /// Identity of the icon request: `.task(id:)` reloads only when the target app changes.
    private var cacheKey: String {
        "\(processID.map(String.init) ?? "-")|\(bundleIdentifier ?? "-")"
    }

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFit()
            } else {
                Image(systemName: "app.fill")
                    .font(.body)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: AppzRowMetrics.appIconSize, height: AppzRowMetrics.appIconSize)
        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        .task(id: cacheKey) {
            // Resolve the icon outside the render pass: no NSWorkspace / NSRunningApplication call in `body`.
            // AppIconCache keeps lookups to one per app, so repeated renders are free.
            guard image == nil else { return }
            image = AppIconCache.shared.icon(processID: processID, bundleIdentifier: bundleIdentifier)
        }
    }
}
