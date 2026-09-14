import SwiftUI

@MainActor
final class MusicBlockerViewModel: ObservableObject {
    @AppStorage("XMusicEnabled") var isEnabled: Bool = false {
        didSet {
            let newValue = isEnabled
            Task { @MainActor [weak self] in
                self?.musicBlockerService.setEnabled(newValue)
            }
        }
    }

    @AppStorage("XMusicReplacement") var replacement: String = "" {
        didSet {
            // Debounce rapid keystroke updates; only propagate if value stabilized
            let newValue = replacement
            Task { @MainActor [weak self] in
                // Small debounce to coalesce rapid edits (e.g., paste)
                try? await Task.sleep(nanoseconds: 100_000_000)
                guard !Task.isCancelled, self?.replacement == newValue else { return }
                self?.musicBlockerService.updateReplacement(newValue)
            }
        }
    }

    @Published var status = "Disabled"
    @Published var hasError = false

    let musicBlockerService: MusicBlockerService

    init(musicBlockerService: MusicBlockerService) {
        self.musicBlockerService = musicBlockerService

        Task { @MainActor [weak self] in
            guard let self else { return }
            self.musicBlockerService.onEvent = { [weak self] event in
                Task { @MainActor in
                    self?.status = event.message
                    self?.hasError = event.isError
                }
            }
            self.musicBlockerService.start(
                isEnabled: self.isEnabled,
                replacementValue: self.replacement
            )

            PermissionManager.shared.onAccessibilityGranted = { [weak self] in
                guard let self else { return }
                if self.isEnabled {
                    self.musicBlockerService.setEnabled(true)
                }
            }
        }
    }

    func saveReplacement(_ value: String) -> Result<Void, MusicReplacement.ValidationError> {
        if value.isEmpty {
            replacement = ""
            return .success(())
        }

        do {
            if let validated = try MusicReplacement.parse(value) {
                replacement = validated.storedValue
            } else {
                replacement = ""
            }
            return .success(())
        } catch let error as MusicReplacement.ValidationError {
            return .failure(error)
        } catch {
            return .failure(.unsupportedValue)
        }
    }

    func cleanup() {
        musicBlockerService.onEvent = nil
    }

    nonisolated deinit {
        // Cannot touch MainActor-isolated service.onEvent from nonisolated deinit
        // Cleanup should be called explicitly via cleanup() before deallocation
    }
}
