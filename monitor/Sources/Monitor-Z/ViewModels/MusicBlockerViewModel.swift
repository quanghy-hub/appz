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
    /// Seam for the accessibility-granted hook; defaults to wiring PermissionManager.shared.
    private let accessibilityGrantedHook: ((@escaping () -> Void) -> Void)?

    init(
        musicBlockerService: MusicBlockerService,
        accessibilityGrantedHook: ((@escaping () -> Void) -> Void)? = nil
    ) {
        self.musicBlockerService = musicBlockerService
        self.accessibilityGrantedHook = accessibilityGrantedHook

        // Wire callbacks synchronously so no event is missed between init and first Task execution.
        self.musicBlockerService.onEvent = { [weak self] event in
            Task { @MainActor in
                self?.status = event.message
                self?.hasError = event.isError
            }
        }
        self.musicBlockerService.start(
            isEnabled: isEnabled,
            replacementValue: replacement
        )

        let hook = accessibilityGrantedHook ?? { callback in
            PermissionManager.shared.onAccessibilityGranted = callback
        }
        hook { [weak self] in
            guard let self else { return }
            if isEnabled {
                self.musicBlockerService.setEnabled(true)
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
        // Clear the accessibility-granted callback this VM registered.
        if accessibilityGrantedHook == nil {
            PermissionManager.shared.onAccessibilityGranted = nil
        }
        // Stop the underlying service (observers, monitors, pending state).
        musicBlockerService.cleanup()
    }

    nonisolated deinit {
        // Cannot touch MainActor-isolated service.onEvent from nonisolated deinit
        // Cleanup should be called explicitly via cleanup() before deallocation
    }
}
