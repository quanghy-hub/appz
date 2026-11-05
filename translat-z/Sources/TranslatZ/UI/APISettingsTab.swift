import SwiftUI

struct APISettingsTab: View {
    @ObservedObject var manager: TranslationManager

    @State private var appIdDraft = CredentialDraft(committed: "")
    @State private var appKeyDraft = CredentialDraft(committed: "")

    private enum Field: Hashable { case appId, appKey }
    @FocusState private var focusedField: Field?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                SettingsSectionTitle(title: "Youdao Zhiyun Account")

                Text("Leave blank to use Youdao's free Dictionary Suggest API.")
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
                    .lineLimit(nil)
                    .fixedSize(horizontal: false, vertical: true)

                TextField("App ID:", text: $appIdDraft.text)
                    .textFieldStyle(.roundedBorder)
                    .focused($focusedField, equals: .appId)
                    .onSubmit { commitAppId() }

                SecureField("App Key / Secret:", text: $appKeyDraft.text)
                    .textFieldStyle(.roundedBorder)
                    .focused($focusedField, equals: .appKey)
                    .onSubmit { commitAppKey() }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(20)
        }
        .onAppear {
            appIdDraft = CredentialDraft(committed: manager.youdaoAppId)
            appKeyDraft = CredentialDraft(committed: manager.youdaoAppKey)
        }
        .onDisappear {
            commitAll()
        }
        .onChange(of: focusedField) { _, newField in
            // Commit whichever field just lost focus.
            if newField != .appId {
                commitAppId()
            }
            if newField != .appKey {
                commitAppKey()
            }
        }
    }

    // MARK: - Private

    private func commitAppId() {
        if let value = appIdDraft.commit() {
            manager.youdaoAppId = value
        }
    }

    private func commitAppKey() {
        if let value = appKeyDraft.commit() {
            manager.youdaoAppKey = value
        }
    }

    private func commitAll() {
        commitAppId()
        commitAppKey()
    }
}
