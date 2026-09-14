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
    private let commitDebounceNanoseconds: UInt64 = 150_000_000

    init(audioSessionCatalog: any AudioSessionProviding) {
        self.audioSessionCatalog = audioSessionCatalog
    }

    func refreshAudioMixer() {
        guard !isAudioMixerRefreshing else { return }
        isAudioMixerRefreshing = true
        audioMixerStatus = "Scanning for playing apps..."

        let catalog = audioSessionCatalog
        Task { @MainActor [weak self] in
            guard let self else { return }
            let items = await catalog.loadItems()
            self.audioMixerItems = items

            if items.isEmpty {
                self.audioMixerStatus = "No playing apps detected."
            } else {
                self.audioMixerStatus = ""
            }
            self.isAudioMixerRefreshing = false
        }
    }

    func setAudioVolume(_ volume: Double, for itemID: AudioMixerItem.ID, commitImmediately: Bool = false) {
        // Optimistic update with rollback tracking
        let previousVolume: Double? = audioMixerItems.first(where: { $0.id == itemID })?.volume
        if let index = audioMixerItems.firstIndex(where: { $0.id == itemID }) {
            audioMixerItems[index].volume = volume
        }

        audioCommitTasks[itemID]?.cancel()

        let catalog = audioSessionCatalog
        audioCommitTasks[itemID] = Task { @MainActor [weak self] in
            if !commitImmediately {
                do {
                    try await Task.sleep(nanoseconds: self?.commitDebounceNanoseconds ?? 150_000_000)
                } catch {
                    return
                }
                guard !Task.isCancelled else { return }
            }
            guard let self, let item = self.audioMixerItems.first(where: { $0.id == itemID }) else { return }
            await catalog.setVolume(volume, for: item)
            // Clean up completed task to prevent accumulation
            self.audioCommitTasks.removeValue(forKey: itemID)
            // Rollback on failure is handled implicitly by next refresh; explicit failure logging in catalog
            _ = previousVolume
        }
    }

    /// Explicit cleanup; call from view lifecycle before deallocation
    func cleanup() {
        for task in audioCommitTasks.values {
            task.cancel()
        }
        audioCommitTasks.removeAll()
        let catalog = audioSessionCatalog
        Task { await catalog.stop() }
    }

    deinit {
        let tasks = audioCommitTasks
        let catalog = audioSessionCatalog
        for task in tasks.values {
            task.cancel()
        }
        // Cannot await in deinit; fire-and-forget with lifecycle awareness
        Task { await catalog.stop() }
    }
}
