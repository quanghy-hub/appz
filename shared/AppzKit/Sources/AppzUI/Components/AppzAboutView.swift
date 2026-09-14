import SwiftUI

/// Màn hình About chuẩn hóa cho hệ sinh thái các ứng dụng indie macOS (Appz).
public struct AppzAboutView: View {
    public let appName: String
    public let version: String
    public let buildNumber: String
    public let appIconName: String
    public let descriptionText: String
    public let copyrightText: String
    public let githubURL: URL?
    public let donateURL: URL?

    public init(
        appName: String,
        version: String = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0",
        buildNumber: String = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1",
        appIconName: String = "AppIcon",
        descriptionText: String,
        copyrightText: String = "© \(Calendar.current.component(.year, from: Date())) HuyAppz. All rights reserved.",
        githubURL: URL? = nil,
        donateURL: URL? = nil
    ) {
        self.appName = appName
        self.version = version
        self.buildNumber = buildNumber
        self.appIconName = appIconName
        self.descriptionText = descriptionText
        self.copyrightText = copyrightText
        self.githubURL = githubURL
        self.donateURL = donateURL
    }

    public var body: some View {
        VStack(spacing: 16) {
            if let image = NSImage(named: appIconName) {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 80, height: 80)
            } else {
                Image(systemName: "app.dashed")
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 80, height: 80)
                    .foregroundColor(.secondary)
            }

            VStack(spacing: 4) {
                Text(appName)
                    .font(.system(size: 20, weight: .bold))

                Text("Version \(version) (Build \(buildNumber))")
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
            }

            Text(descriptionText)
                .font(.system(size: 13))
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 280)

            Divider()

            HStack(spacing: 12) {
                if let githubURL {
                    Link(destination: githubURL) {
                        Label("GitHub", systemImage: "link")
                    }
                    .buttonStyle(.bordered)
                }

                if let donateURL {
                    Link(destination: donateURL) {
                        Label("Ủng hộ tác giả", systemImage: "cup.and.saucer.fill")
                    }
                    .buttonStyle(.borderedProminent)
                }
            }

            Text(copyrightText)
                .font(.system(size: 11))
                .foregroundColor(.secondary.opacity(0.8))
                .padding(.top, 4)
        }
        .padding(24)
        .frame(width: 340)
    }
}
