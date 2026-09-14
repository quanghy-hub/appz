import SwiftUI

struct APISettingsTab: View {
    @ObservedObject var manager: TranslationManager

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                SettingsSectionTitle(title: "Youdao Zhiyun Account")

                Text("Leave blank to use Youdao's free Dictionary Suggest API.")
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
                    .lineLimit(nil)
                    .fixedSize(horizontal: false, vertical: true)

                TextField("App ID:", text: $manager.youdaoAppId)
                    .textFieldStyle(.roundedBorder)

                SecureField("App Key / Secret:", text: $manager.youdaoAppKey)
                    .textFieldStyle(.roundedBorder)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(20)
        }
    }
}
