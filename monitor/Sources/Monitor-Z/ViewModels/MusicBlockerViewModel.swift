import SwiftUI

@MainActor
final class MusicBlockerViewModel: ObservableObject {
    @AppStorage("MusicBlockerEnabled") var isEnabled: Bool = false {
        didSet {
            let newValue = isEnabled
            Task { @MainActor [weak self] in
                self?.musicBlockerService.setEnabled(newValue)
            }
        }
    }

    @AppStorage("MusicBlockerReplacement") var replacement: String = "" {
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

    @Published var status = "Đã tắt"
    @Published var hasError = false

    let musicBlockerService: MusicBlockerService
    /// Injected by the composition root; nil only on the test path that supplies a hook.
    private let permissionManager: PermissionManager?
    /// Seam for the accessibility-granted hook; used only when no manager is injected.
    private let accessibilityGrantedHook: ((@escaping () -> Void) -> Void)?

    init(
        musicBlockerService: MusicBlockerService,
        permissionManager: PermissionManager? = nil,
        accessibilityGrantedHook: ((@escaping () -> Void) -> Void)? = nil
    ) {
        Self.migrateLegacyKeys()
        self.musicBlockerService = musicBlockerService
        self.permissionManager = permissionManager
        self.accessibilityGrantedHook = accessibilityGrantedHook

        // Wire callbacks synchronously so no event is missed between init and first Task execution.
        self.musicBlockerService.onEvent = { [weak self] event in
            Task { @MainActor in
                self?.status = event.message
                self?.hasError = event.isError
            }
        }
        self.musicBlockerService.updateReplacement(replacement)
        self.musicBlockerService.setEnabled(isEnabled)

        let callback: () -> Void = { [weak self] in
            guard let self else { return }
            if isEnabled {
                self.musicBlockerService.setEnabled(true)
            }
        }
        if let permissionManager {
            permissionManager.onAccessibilityGranted = callback
            // Revoke while running: stop the blocker so it does not keep monitoring without
            // the Accessibility permission it depends on.
            permissionManager.onAccessibilityDenied = { [weak self] in
                guard let self, self.isEnabled else { return }
                musicBlockerService.setEnabled(false)
            }
        } else if let accessibilityGrantedHook {
            accessibilityGrantedHook(callback)
        }
        // No shared-manager fallback: production injects the manager, and tests inject a hook.
    }

    /// One-time migration from the legacy XMusic* defaults keys to the normalized MusicBlocker* names.
    /// Runs before any @AppStorage read in init; a normalized key already set always wins.
    private static func migrateLegacyKeys(defaults: UserDefaults = .standard) {
        let migrations: [(legacy: String, current: String)] = [
            ("XMusicEnabled", "MusicBlockerEnabled"),
            ("XMusicReplacement", "MusicBlockerReplacement")
        ]
        for (legacy, current) in migrations where defaults.object(forKey: current) == nil {
            if let value = defaults.object(forKey: legacy) {
                defaults.set(value, forKey: current)
                defaults.removeObject(forKey: legacy)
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
        permissionManager?.onAccessibilityGranted = nil
        permissionManager?.onAccessibilityDenied = nil
        // Stop the underlying service (observers, monitors, pending state).
        musicBlockerService.cleanup()
    }

    nonisolated deinit {
        // Cannot touch MainActor-isolated service.onEvent from nonisolated deinit
        // Cleanup should be called explicitly via cleanup() before deallocation
    }
}
