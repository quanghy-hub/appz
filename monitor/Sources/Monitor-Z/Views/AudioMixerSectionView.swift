import SwiftUI

// MARK: - Volume formatting (internal so tests can reach it)

/// Converts a volume scalar to an integer percentage.
/// Uses `.rounded()` so 0.994 → 99, 0.995 → 100; NaN/negative → 0.
func mixerVolumePercent(_ volume: Double) -> Int {
    guard volume.isFinite, volume >= 0 else { return 0 }
    return Int((volume * 100).rounded())
}

struct AudioMixerSectionView: View {
    @EnvironmentObject var audioMixerVM: AudioMixerViewModel
    @ObservedObject var permissionManager: PermissionManager = .shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center) {
                Text("VOLUME MIXER")
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundStyle(.secondary)
                    .tracking(1.5)

                Spacer()

                Button {
                    audioMixerVM.refreshAudioMixer()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11, weight: .semibold))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .disabled(audioMixerVM.isAudioMixerRefreshing)
            }

            if audioMixerVM.audioMixerItems.isEmpty {
                Text(audioMixerVM.audioMixerStatus)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 8)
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
        }
        .onChange(of: permissionManager.isBrowserAudioAvailable) { _, available in
            audioMixerVM.setBrowserAudioAvailable(available)
        }
    }

    /// Quá `maxVisibleRows` app thì cuộn trong khung cố định để popup không dài quá màn hình.
    @ViewBuilder
    private var mixerRows: some View {
        let rows = VStack(spacing: AudioMixerRow.spacing) {
            ForEach(audioMixerVM.audioMixerItems) { item in
                // Rows address their item by id so the volume track always reads the observed collection
                // (passing the struct snapshot meant slider moves never re-rendered the row).
                AudioMixerRow(itemID: item.id)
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
    private static let scrollHeight = CGFloat(maxVisibleRows) * (AudioMixerRow.height + AudioMixerRow.spacing)
        - AudioMixerRow.spacing
}

private struct AudioMixerRow: View {
    static let height: CGFloat = 28
    static let spacing: CGFloat = 12

    @EnvironmentObject var audioMixerVM: AudioMixerViewModel
    @ObservedObject var permissionManager: PermissionManager = .shared
    let itemID: AudioMixerItem.ID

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
        return HStack(spacing: 8) {
            AudioMixerAppIcon(processID: item.processID, bundleIdentifier: item.bundleIdentifier)

            Text(item.displayTitle)
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .foregroundStyle(.primary)
                .lineLimit(1)
                .frame(width: 120, alignment: .leading)
                .help(item.displayTitle)

            VolumeTrack(
                value: Binding(
                    get: { liveItem?.volume ?? item.volume },
                    set: { audioMixerVM.setAudioVolume($0, for: itemID) }
                ),
                range: 0 ... item.maxVolume
            )
            .frame(height: 18)
            .disabled(!canAdjust)
            .help(volumeHelp(for: item))

            Text("\(Self.volumePercent(item.volume))%")
                .font(.system(size: 13, weight: .bold, design: .rounded).monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 42, alignment: .trailing)

            Button {
                audioMixerVM.setAudioVolume(1, for: itemID, commitImmediately: true)
            } label: {
                Image(systemName: "arrow.counterclockwise")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color.secondary.opacity(item.isDefaultVolume ? 0.35 : 1))
                    .frame(width: 16, height: 18)
            }
            .buttonStyle(.plain)
            .disabled(item.isDefaultVolume || !canAdjust)
            .help("Reset to 100%")

            Image(systemName: item.volume <= 0.001 ? "speaker.slash.fill" : "speaker.wave.2.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 16)
        }
        .frame(height: Self.height)
    }

    private func canAdjustVolume(for item: AudioMixerItem) -> Bool {
        guard item.canSetVolume else { return false }
        return item.kind != .browserTab || permissionManager.isBrowserAudioAvailable
    }

    private func volumeHelp(for item: AudioMixerItem) -> String {
        if item.kind == .browserTab, !permissionManager.isBrowserAudioAvailable {
            return "Browser-tab volume needs Apple Events permission. Open the Permissions window to enable it."
        }
        return "Volume for \(item.displayTitle)"
    }

    /// G6: delegates to internal free function.
    static func volumePercent(_ volume: Double) -> Int {
        mixerVolumePercent(volume)
    }
}

private struct VolumeTrack: View {
    @Binding var value: Double
    let range: ClosedRange<Double>

    var body: some View {
        GeometryReader { proxy in
            let width = max(proxy.size.width, 1)
            let progress = normalizedProgress
            let knobSize = 18.0

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.secondary.opacity(0.18))
                    .frame(height: 5)

                Capsule()
                    .fill(Color.blue)
                    .frame(width: max(knobSize / 2, width * progress), height: 5)

                Circle()
                    .fill(Color(nsColor: .systemGray))
                    .frame(width: knobSize, height: knobSize)
                    .shadow(color: .black.opacity(0.18), radius: 1, x: 0, y: 1)
                    .offset(x: min(max(0, width * progress - knobSize / 2), width - knobSize))
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        setValue(locationX: gesture.location.x, width: width)
                    }
            )
        }
    }

    private var normalizedProgress: Double {
        let span = range.upperBound - range.lowerBound
        guard span > 0 else { return 0 }
        return min(max((value - range.lowerBound) / span, 0), 1)
    }

    private func setValue(locationX: CGFloat, width: CGFloat) {
        let progress = min(max(Double(locationX / width), 0), 1)
        value = range.lowerBound + (range.upperBound - range.lowerBound) * progress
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
                    .font(.system(size: 18))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: 28, height: 28)
        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        .task(id: cacheKey) {
            // Resolve the icon outside the render pass: no NSWorkspace / NSRunningApplication call in `body`.
            // AppIconCache keeps lookups to one per app, so repeated renders are free.
            guard image == nil else { return }
            image = AppIconCache.shared.icon(processID: processID, bundleIdentifier: bundleIdentifier)
        }
    }
}
