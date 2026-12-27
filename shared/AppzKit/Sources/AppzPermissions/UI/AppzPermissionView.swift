import AppKit
import AppzUI
import SwiftUI

@MainActor
struct AppzPermissionView: View {
    @ObservedObject var coordinator: PermissionCoordinator
    var onClose: (() -> Void)?

    @State private var isPulsing = false
    @Environment(\.scenePhase) private var scenePhase

    init(coordinator: PermissionCoordinator, onClose: (() -> Void)? = nil) {
        self.coordinator = coordinator
        self.onClose = onClose
    }

    var body: some View {
        VStack(spacing: 20) {
            // Header
            VStack(spacing: 8) {
                ZStack {
                    Circle()
                        .fill(LinearGradient(
                            colors: coordinator.appIdentity.gradientColors,
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ))
                        .frame(width: 56, height: 56)

                    Image(systemName: coordinator.appIdentity.iconSystemName)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 28, height: 28)
                        .foregroundColor(.white)
                }
                .shadow(color: (coordinator.appIdentity.gradientColors.first ?? .blue).opacity(0.3), radius: 8, x: 0, y: 4)

                Text("Cấp quyền cho \(coordinator.appIdentity.name)")
                    .font(.system(size: 18, weight: .bold))

                Text(coordinator.appIdentity.subtitle)
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 16)
            }

            // Cards
            VStack(spacing: 12) {
                ForEach(coordinator.items) { item in
                    let granted = coordinator.isGranted(for: item)
                    permissionCard(item: item, isGranted: granted)
                }
            }

            // Footer
            HStack {
                if coordinator.isMonitoring {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(Color.orange)
                            .frame(width: 7, height: 7)
                            .opacity(isPulsing && scenePhase == .active ? 0.3 : 1.0)
                            .animation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true), value: isPulsing)
                        Text("Đang lắng nghe cấp quyền...")
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                    }
                    .onAppear { isPulsing = scenePhase == .active }
                    .onChange(of: scenePhase) { _, phase in isPulsing = phase == .active }
                }

                Spacer()

                if let onClose {
                    Button(action: onClose) {
                        Text(coordinator.allRequiredGranted ? "Đã xong" : "Để sau")
                            .font(.system(size: 12, weight: .medium))
                            .padding(.horizontal, 16)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(coordinator.allRequiredGranted ? .green : .secondary)
                }
            }
        }
        .padding(24)
        // Dùng kích thước chuẩn chung (cửa sổ cấp quyền) thay vì số cứng để nội dung không bị cắt.
        .frame(width: AppzPanelMetrics.permissionWindowWidth)
    }

    private func permissionCard(item: PermissionItem, isGranted: Bool) -> some View {
        HStack(alignment: .center, spacing: 14) {
            Image(systemName: item.iconSystemName)
                .font(.system(size: 20))
                .foregroundColor(isGranted ? .green : .orange)
                .frame(width: 32, height: 32)
                .background(
                    Circle()
                        .fill((isGranted ? Color.green : Color.orange).opacity(0.12))
                )

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(item.title)
                        .font(.system(size: 13, weight: .semibold))
                    if item.isRequired {
                        Text("Bắt buộc")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundColor(.orange)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(
                                Capsule().fill(Color.orange.opacity(0.15))
                            )
                    }
                }

                Text(item.description)
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer()

            if isGranted {
                HStack(spacing: 4) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundColor(.green)
                    Text("Đã cấp")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.green)
                }
            } else {
                Button("Cấp quyền") {
                    coordinator.requestPermission(for: item)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color(nsColor: .controlBackgroundColor))
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(isGranted ? Color.green.opacity(0.3) : Color.orange.opacity(0.3), lineWidth: 1)
                )
        )
    }
}
