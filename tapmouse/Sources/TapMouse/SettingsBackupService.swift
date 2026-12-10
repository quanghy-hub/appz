import AppKit
import Foundation
import TapMouseCore
import UniformTypeIdentifiers

/// Sao lưu/khôi phục cấu hình: panel chọn file, đọc/ghi IO, và xác nhận khôi phục.
/// Tách khỏi View (`SettingsTuningSections`) để lớp View không chứa file IO hay panel;
/// logic và thông báo hiển thị giữ nguyên 1-1, View chỉ map kết quả sang feedback.
@MainActor
enum SettingsBackupService {
    enum BackupResult {
        case saved(fileName: String)
        case failed(message: String)
        case cancelled
    }

    enum RestoreResult {
        case restored(config: AppConfig, fileName: String)
        case failed(message: String)
        case cancelled
    }

    static func saveBackup(config: AppConfig, completion: @escaping @MainActor (BackupResult) -> Void) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd"
        panel.nameFieldStringValue = "TapMouse-Backup-\(df.string(from: Date())).json"
        panel.begin { response in
            guard response == .OK, let url = panel.url else {
                completion(.cancelled)
                return
            }

            do {
                try SettingsConfigArchive.encode(config).write(to: url, options: [.atomic])
                completion(.saved(fileName: url.lastPathComponent))
            } catch {
                completion(.failed(message: error.localizedDescription))
            }
        }
    }

    static func loadRestoreConfig(completion: @escaping @MainActor (RestoreResult) -> Void) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.begin { response in
            guard response == .OK, let url = panel.url else {
                completion(.cancelled)
                return
            }

            do {
                let data = try Data(contentsOf: url)
                let loadedConfig = try SettingsConfigArchive.decode(data)

                guard confirmRestore(loadedConfig, fileName: url.lastPathComponent) else {
                    completion(.cancelled)
                    return
                }

                completion(.restored(config: loadedConfig, fileName: url.lastPathComponent))
            } catch {
                completion(.failed(message: error.localizedDescription))
            }
        }
    }

    private static func confirmRestore(_ config: AppConfig, fileName: String) -> Bool {
        let alert = NSAlert()
        alert.messageText = "Khôi phục cấu hình?"
        alert.informativeText = restoreSummary(for: config, fileName: fileName)
        alert.alertStyle = SettingsConfigArchive.shellCommands(in: config).isEmpty ? .informational : .warning
        alert.addButton(withTitle: "Khôi phục")
        alert.addButton(withTitle: "Huỷ")
        return alert.runModal() == .alertFirstButtonReturn
    }

    private static func restoreSummary(for config: AppConfig, fileName: String) -> String {
        let trackpadCount = config.trackpad.mappings.filter(\.isActive).count
        let buttonCount = config.buttonActions.profiles.flatMap(\.mappings).filter(\.isActive).count
        let holdCount = config.holdCombo.layers.flatMap(\.secondaryMappings).filter(\.isActive).count
        let commands = SettingsConfigArchive.shellCommands(in: config)

        var lines = [
            "Khôi phục \(fileName) sẽ thay thế toàn bộ cài đặt TapMouse hiện tại.",
            "",
            "Bản sao lưu này chứa:",
            "• \(trackpadCount) cử chỉ bàn di chuột đang hoạt động",
            "• \(buttonCount) hành động nút",
            "• \(holdCount) ánh xạ phím bổ trợ giữ",
            "• \(commands.count) tập lệnh shell"
        ]

        if !commands.isEmpty {
            let preview = commands.prefix(3).map { "• \($0)" }.joined(separator: "\n")
            let remainingCount = commands.count - min(commands.count, 3)
            let remainder = remainingCount > 0 ? "\n… và \(remainingCount) mục khác." : ""
            lines.append("")
            lines.append("Các tập lệnh này chạy dưới tài khoản người dùng của bạn khi ánh xạ của chúng được kích hoạt:")
            lines.append(preview + remainder)
            lines.append("Chỉ khôi phục nếu bạn tin tưởng tệp này.")
        }

        return lines.joined(separator: "\n")
    }
}
