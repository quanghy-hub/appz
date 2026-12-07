import AppKit
import SwiftUI

@MainActor
final class AudioMixerViewModel: ObservableObject {
    @Published var audioMixerItems: [AudioMixerItem] = []
    @Published var audioMixerStatus = "Làm mới để quét ứng dụng đang phát"
    @Published var isAudioMixerRefreshing = false

    let audioSessionCatalog: any AudioSessionProviding
    /// Pending debounced commits, keyed by item id. Each entry keeps its own identity so a task can tell
    /// whether it is still the current one before removing an entry that a newer task may own.
    private struct CommitTask {
        let id: UUID
        let task: Task<Void, Never>
    }

    private var audioCommitTasks: [AudioMixerItem.ID: CommitTask] = [:]
    /// Mirrors `PermissionManager.isBrowserAudioAvailable`. When false, browser-tab slider commits are dropped
    /// before they reach AppleScript instead of failing once per tick.
    private(set) var isBrowserAudioAvailable = true
    /// Debounce interval for slider volume commits to avoid CoreAudio thrashing
    let commitDebounceNanoseconds: UInt64
    private var didStop = false

    init(audioSessionCatalog: any AudioSessionProviding, commitDebounceNanoseconds: UInt64 = 150_000_000) {
        self.audioSessionCatalog = audioSessionCatalog
        self.commitDebounceNanoseconds = commitDebounceNanoseconds
    }

    func refreshAudioMixer() {
        guard !isAudioMixerRefreshing else { return }
        isAudioMixerRefreshing = true
        audioMixerStatus = "Đang quét ứng dụng đang phát..."

        let catalog = audioSessionCatalog
        Task { @MainActor [weak self] in
            guard let self else { return }
            let items = await catalog.loadItems()
            audioMixerItems = items

            if items.isEmpty {
                audioMixerStatus = "Không phát hiện ứng dụng đang phát."
            } else {
                audioMixerStatus = ""
            }
            isAudioMixerRefreshing = false
        }
    }

    func setBrowserAudioAvailable(_ available: Bool) {
        isBrowserAudioAvailable = available
        if !available {
            // Cancel pending commits for browser tabs so a revoked permission does not leave a queued write.
            for item in audioMixerItems where item.kind == .browserTab {
                audioCommitTasks[item.id]?.task.cancel()
                audioCommitTasks.removeValue(forKey: item.id)
            }
        }
    }

    func setAudioVolume(_ volume: Double, for itemID: AudioMixerItem.ID, commitImmediately: Bool = false) {
        if !isBrowserAudioAvailable,
           let item = audioMixerItems.first(where: { $0.id == itemID }),
           item.kind == .browserTab
        {
            audioMixerStatus = "Âm lượng tab trình duyệt cần quyền Apple Events."
            return
        }

        // Optimistic update
        if let index = audioMixerItems.firstIndex(where: { $0.id == itemID }) {
            audioMixerItems[index].volume = volume
        }

        audioCommitTasks[itemID]?.task.cancel()

        let catalog = audioSessionCatalog
        let debounce = commitDebounceNanoseconds
        let commitID = UUID()
        let task = Task { @MainActor [weak self] in
            if !commitImmediately {
                do {
                    try await Task.sleep(nanoseconds: debounce)
                } catch {
                    return
                }
                guard !Task.isCancelled else { return }
            }
            guard let self else { return }
            guard let item = audioMixerItems.first(where: { $0.id == itemID }) else {
                removeCommitTask(itemID: itemID, id: commitID)
                return
            }
            await catalog.setVolume(volume, for: item)
            removeCommitTask(itemID: itemID, id: commitID)
        }
        audioCommitTasks[itemID] = CommitTask(id: commitID, task: task)
    }

    /// Removes a commit entry only when it still belongs to `id`.
    /// A newer commit for the same item must stay registered so the next slider move / cleanup can cancel it.
    private func removeCommitTask(itemID: AudioMixerItem.ID, id: UUID) {
        guard audioCommitTasks[itemID]?.id == id else { return }
        audioCommitTasks.removeValue(forKey: itemID)
    }

    /// Explicit cleanup; call from view lifecycle before deallocation
    func cleanup() {
        for commit in audioCommitTasks.values {
            commit.task.cancel()
        }
        audioCommitTasks.removeAll()
        guard !didStop else { return }
        didStop = true
        let catalog = audioSessionCatalog
        Task { await catalog.stop() }
    }

    isolated deinit {
        for commit in audioCommitTasks.values {
            commit.task.cancel()
        }
        audioCommitTasks.removeAll()
        guard !didStop else { return }
        didStop = true
        let catalog = audioSessionCatalog
        Task { await catalog.stop() }
    }
}
