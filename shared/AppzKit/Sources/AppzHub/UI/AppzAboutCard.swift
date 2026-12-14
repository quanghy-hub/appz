import AppKit
import AppzUI
import SwiftUI

/// Card "Giới thiệu" dùng chung: phiên bản hiện tại và nút kiểm tra cập nhật qua GitHub Releases.
public struct AppzAboutCard: View {
    public enum Style: Sendable {
        /// Card có tiêu đề, dùng trong cửa sổ Settings.
        case card
        /// Nội dung trần, dùng trong popup/menu bar.
        case plain
    }

    public enum CheckState: Equatable {
        case idle
        case checking
        case upToDate
        case update(UpdateInfo)
        case noRelease
        case needsToken
        case failed(String)
    }

    private let metadata: AppMetadata
    private let owner: String
    private let repo: String
    private let tagPrefix: String?
    private let style: Style
    private let currentVersion: SemanticVersion
    @State private var state: CheckState = .idle
    @State private var tokenInput = ""
    @State private var tokenSaveFailed = false

    /// - Parameters:
    ///   - tagPrefix: tiền tố tag của app trong monorepo, ví dụ "dictation-z-".
    public init(
        metadata: AppMetadata,
        owner: String,
        repo: String,
        tagPrefix: String? = nil,
        style: Style = .card
    ) {
        self.metadata = metadata
        self.owner = owner
        self.repo = repo
        self.tagPrefix = tagPrefix
        self.style = style
        currentVersion = metadata.semanticVersion ?? SemanticVersion(major: 0, minor: 0, patch: 0)
    }

    public var body: some View {
        switch style {
        case .card:
            AppzSettingsCard(title: "Giới thiệu", icon: "info.circle") {
                content
            }
        case .plain:
            content
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            HStack(spacing: 10) {
                Button("Kiểm tra cập nhật") { check() }
                    .controlSize(.small)
                    .disabled(state == .checking)
                status
            }
            if state == .needsToken {
                tokenField
            }
            Text("Mã nguồn: \(owner)/\(repo)")
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(metadata.name)
                .font(.system(size: 12, weight: .semibold))
            Spacer()
            Text("v\(metadata.versionLine)")
                .font(.system(size: 11).monospacedDigit())
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var status: some View {
        switch state {
        case .idle:
            EmptyView()
        case .checking:
            ProgressView()
                .controlSize(.small)
        case .upToDate:
            Text("Bạn đang dùng bản mới nhất.")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        case let .update(info):
            Text("Có bản \(info.version.description)")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.orange)
            Button("Mở bản phát hành") { NSWorkspace.shared.open(info.downloadURL) }
                .controlSize(.small)
        case .noRelease:
            Text("Chưa có bản phát hành nào.")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        case .needsToken:
            Text("Repo riêng tư: cần token GitHub.")
                .font(.system(size: 11))
                .foregroundStyle(.orange)
        case let .failed(message):
            Text(message)
                .font(.system(size: 11))
                .foregroundStyle(.red)
                .lineLimit(2)
        }
    }

    private var tokenField: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                SecureField("GitHub token (repo scope)", text: $tokenInput)
                    .textFieldStyle(.roundedBorder)
                    .controlSize(.small)
                Button("Lưu token") { saveToken() }
                    .controlSize(.small)
                    .disabled(tokenInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            if tokenSaveFailed {
                Text("Không lưu được token vào Keychain.")
                    .font(.system(size: 10))
                    .foregroundStyle(.red)
            } else {
                Text("Token chỉ lưu trong Keychain của app này trên máy này (mỗi app có quyền Keychain riêng theo signing identity).")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func saveToken() {
        tokenSaveFailed = !HubTokenStore.save(tokenInput)
        guard !tokenSaveFailed else { return }
        tokenInput = ""
        check()
    }

    private func check() {
        state = .checking
        let checker = UpdateChecker(
            owner: owner,
            repo: repo,
            currentVersion: currentVersion,
            tagPrefix: tagPrefix,
            token: HubTokenStore.read()
        )
        Task { @MainActor in
            await apply(checker.check())
        }
    }

    @MainActor
    private func apply(_ result: UpdateCheckResult) {
        switch result {
        case .upToDate:
            state = .upToDate
        case let .updateAvailable(info):
            state = .update(info)
        case .noMatchingRelease:
            state = .noRelease
        case .authenticationRequired:
            state = .needsToken
        case let .failed(message):
            state = .failed(message)
        }
    }
}
