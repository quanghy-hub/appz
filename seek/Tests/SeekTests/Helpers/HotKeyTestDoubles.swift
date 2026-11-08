import AppzHotKey
import Foundation

// MARK: - Shared test doubles for SeekHotKeyController

/// Returns a SeekHotKeyController backed by no-op injected closures.
/// No real Carbon hotkeys are registered.
@MainActor
func makeNoOpHotKeyController() -> SeekHotKeyController {
    SeekHotKeyController(
        onTrigger: {},
        registrar: { _, _ in nil },
        unregistrar: { _ in }
    )
}
