import AppKit
import Foundation

/// Danh sách app đang mở có giao diện, hiện khi thanh tìm chưa có chữ.
@MainActor
enum RunningApps {
    struct Info: Equatable {
        let bundleID: String?
        let name: String?
        let url: URL?
        let isRegular: Bool
    }

    static func current(
        excluding ownBundleID: String? = Bundle.main.bundleIdentifier,
        limit: Int = SearchLimits.defaultRunningLimit,
        applicationProvider: @MainActor () -> [NSRunningApplication] = { NSWorkspace.shared.runningApplications }
    ) -> [AppEntry] {
        let infos = applicationProvider().map {
            Info(
                bundleID: $0.bundleIdentifier,
                name: $0.localizedName,
                url: $0.bundleURL,
                isRegular: $0.activationPolicy == .regular
            )
        }
        return entries(from: infos, excluding: ownBundleID, limit: limit)
    }

    static func entries(from infos: [Info], excluding ownBundleID: String?, limit: Int) -> [AppEntry] {
        let entries: [AppEntry] = infos.compactMap { info in
            guard info.isRegular, let url = info.url, ownBundleID == nil || info.bundleID != ownBundleID else { return nil }
            return AppEntry(bundleURL: url, name: info.name, bundleID: info.bundleID)
        }
        let sorted = entries.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        return Array(sorted.prefix(limit))
    }
}
