import AppzHotKey
import Combine
import Foundation
import os.log

@MainActor
protocol AppHotKeyRegistrar: AnyObject {
    @discardableResult
    func register(shortcut: AppzShortcut, action: @escaping () -> Void) -> UInt32?
    func unregisterAll()
}

extension AppzGlobalHotKeyManager: AppHotKeyRegistrar {}

struct AppHotKeyActions {
    let selectionTranslate: () -> Void
    let searchSelection: () -> Void
    let hoverTranslate: () -> Void
    let showClipz: () -> Void
    let clipzCapture: () -> Void
    let clipzWindowCapture: () -> Void
    let clipzOCR: () -> Void
    #if DEBUG
        let uiDebugCapture: () -> Void
        let uiDebugWindowCapture: () -> Void
    #endif
    let screenRecordWindow: () -> Void
}

/// Một xung đột phím tắt đã phát hiện, hiển thị trong Settings > Dictation.
struct HotkeyConflict: Identifiable {
    let id = UUID()
    let candidateName: String
    let shortcutDisplay: String
    let conflictingName: String
}

@MainActor
final class AppHotKeyCoordinator: ObservableObject {
    static let shared = AppHotKeyCoordinator()

    /// Mọi xung đột phát hiện ở lần đăng ký gần nhất (trùng nhau + đụng phím reserved của dictation).
    @Published private(set) var conflicts: [HotkeyConflict] = []
    private var reservedConflictList: [HotkeyConflict] = []
    private var duplicateConflictList: [HotkeyConflict] = []
    private struct ShortcutKey: Hashable {
        let modifiers: Set<AppzKeyModifier>
        let keyCode: UInt16

        init(_ shortcut: AppzShortcut) {
            modifiers = Set(shortcut.modifiers)
            keyCode = shortcut.keyCode
        }
    }

    private var lastPlan: AppHotKeyRegistrationPlan?
    private var lastReservedKeys: [String: ShortcutKey] = [:]
    let registrar: AppHotKeyRegistrar

    init(registrar: AppHotKeyRegistrar = AppzGlobalHotKeyManager.shared) {
        self.registrar = registrar
    }

    func registerAll(
        appSettings: AppSettings,
        screenRecordingSettings: ScreenRecordingSettings,
        actions: AppHotKeyActions,
        force: Bool = false,
        reservedShortcuts: [(name: String, shortcut: AppzShortcut)] = []
    ) {
        let candidates = AppHotKeyRegistrationPlan.makeCandidates(
            appSettings: appSettings,
            screenRecordingSettings: screenRecordingSettings,
            actions: actions
        )
        let newPlan = AppHotKeyRegistrationPlan(snapshots: candidates.map(AppHotKeySnapshot.init))
        let reservedKeys = Dictionary(
            reservedShortcuts.map { ($0.name, ShortcutKey($0.shortcut)) },
            uniquingKeysWith: { first, _ in first }
        )

        if !force, let lastPlan, lastPlan == newPlan {
            if lastReservedKeys != reservedKeys {
                lastReservedKeys = reservedKeys
                reservedConflictList = collectReservedConflicts(
                    candidates: candidates,
                    reservedShortcuts: reservedShortcuts
                )
                refreshConflicts()
            }
            return
        }
        lastPlan = newPlan
        lastReservedKeys = reservedKeys

        registrar.unregisterAll()

        let log = OSLog(subsystem: "com.best.textz", category: "capture")
        duplicateConflictList = []
        var registeredByKey: [ShortcutKey: String] = [:]
        for candidate in candidates {
            guard candidate.isEnabled, let shortcut = candidate.shortcut else { continue }
            let key = ShortcutKey(shortcut)
            if let existingName = registeredByKey[key] {
                os_log(
                    .error,
                    log: log,
                    "Skipping duplicate shortcut for %{public}@ (already assigned to %{public}@)",
                    candidate.name,
                    existingName
                )
                DebugLog.write("[hotkey] duplicate skipped candidate=\(candidate.name) winner=\(existingName) shortcut=\(shortcut.storageString)")
                duplicateConflictList.append(HotkeyConflict(
                    candidateName: candidate.name,
                    shortcutDisplay: shortcut.displayString,
                    conflictingName: existingName
                ))
                continue
            }
            let id = registrar.register(shortcut: shortcut, action: candidate.action)
            if id == nil {
                os_log(.error, log: log, "Unable to register shortcut: %{public}@", candidate.name)
            } else {
                registeredByKey[key] = candidate.name
            }
        }
        reservedConflictList = collectReservedConflicts(
            candidates: candidates,
            reservedShortcuts: reservedShortcuts
        )
        refreshConflicts()
    }

    private func refreshConflicts() {
        conflicts = duplicateConflictList + reservedConflictList
    }

    /// Vừa ghi log vừa thu thập xung đột đụng phím reserved để Settings hiển thị.
    private func collectReservedConflicts(
        candidates: [AppHotKeyCandidate],
        reservedShortcuts: [(name: String, shortcut: AppzShortcut)]
    ) -> [HotkeyConflict] {
        guard !reservedShortcuts.isEmpty else { return [] }
        let log = OSLog(subsystem: "com.best.textz", category: "capture")
        let reservedByKey = Dictionary(
            reservedShortcuts.map { (ShortcutKey($0.shortcut), $0.name) },
            uniquingKeysWith: { first, _ in first }
        )
        var result: [HotkeyConflict] = []
        for candidate in candidates {
            guard candidate.isEnabled, let shortcut = candidate.shortcut else { continue }
            if let reservedName = reservedByKey[ShortcutKey(shortcut)] {
                os_log(
                    .error,
                    log: log,
                    "Shortcut conflict between %{public}@ and %{public}@",
                    candidate.name,
                    reservedName
                )
                DebugLog.write("[hotkey] conflict candidate=\(candidate.name) reserved=\(reservedName) shortcut=\(shortcut.storageString)")
                result.append(HotkeyConflict(
                    candidateName: candidate.name,
                    shortcutDisplay: shortcut.displayString,
                    conflictingName: reservedName
                ))
            }
        }
        return result
    }
}
