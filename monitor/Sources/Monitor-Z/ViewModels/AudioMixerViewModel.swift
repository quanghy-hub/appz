import AppKit
import SwiftUI

@MainActor
final class AudioMixerViewModel: ObservableObject {
    @Published var audioMixerItems: [AudioMixerItem] = []
    @Published var audioMixerStatus = "Refresh to scan playing apps"
    @Published var isAudioMixerRefreshing = false

    let audioSessionCatalog: any AudioSessionProviding
    private var audioCommitTasks: [AudioMixerItem.ID: Task<Void, Never>] = [:]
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
        audioMixerStatus = "Scanning for playing apps..."

        let catalog = audioSessionCatalog
        Task { @MainActor [weak self] in
            guard let self else { return }
            let items = await catalog.loadItems()
            audioMixerItems = items

            if items.isEmpty {
                audioMixerStatus = "No playing apps detected."
            } else {
                audioMixerStatus = ""
            }
            isAudioMixerRefreshing = false
        }
    }

    func setAudioVolume(_ volume: Double, for itemID: AudioMixerItem.ID, commitImmediately: Bool = false) {
        // Optimistic update
        if let index = audioMixerItems.firstIndex(where: { $0.id == itemID }) {
            audioMixerItems[index].volume = volume
        }

        audioCommitTasks[itemID]?.cancel()

        let catalog = audioSessionCatalog
        let debounce = commitDebounceNanoseconds
        audioCommitTasks[itemID] = Task { @MainActor [weak self] in
            if !commitImmediately {
                do {
                    try await Task.sleep(nanoseconds: debounce)
                } catch {
                    return
                }
                guard !Task.isCancelled else { return }
            }
            guard let self, let item = audioMixerItems.first(where: { $0.id == itemID }) else { return }
            await catalog.setVolume(volume, for: item)
            // Clean up completed task to prevent accumulation
            audioCommitTasks.removeValue(forKey: itemID)
        }
    }

    /// Explicit cleanup; call from view lifecycle before deallocation
    func cleanup() {
        for task in audioCommitTasks.values {
            task.cancel()
        }
        audioCommitTasks.removeAll()
        guard !didStop else { return }
        didStop = true
        let catalog = audioSessionCatalog
        Task { await catalog.stop() }
    }

    isolated deinit {
        for task in audioCommitTasks.values {
            task.cancel()
        }
        audioCommitTasks.removeAll()
        guard !didStop else { return }
        didStop = true
        let catalog = audioSessionCatalog
        Task { await catalog.stop() }
    }
}
