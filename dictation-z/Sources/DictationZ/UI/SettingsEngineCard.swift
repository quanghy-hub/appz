import AppzUI
import SwiftUI

// MARK: - Card thứ tự engine

// Tách khỏi SettingsView.swift cho gọn (giới hạn độ dài type body), dùng chung state của SettingsView.

extension SettingsView {
    var engineSection: some View {
        AppzSettingsCard(title: "Thứ tự engine", icon: "arrow.up.arrow.down") {
            VStack(spacing: 8) {
                ForEach(Array(preferences.engineOrder.enumerated()), id: \.element) { index, kind in
                    engineRow(index: index, kind: kind)
                }

                HStack {
                    Toggle("Tự chuyển engine khi lỗi hoặc quá tải", isOn: $preferences.autoFallback)
                        .toggleStyle(.checkbox)
                    Spacer()
                    Button("Mặc định") { preferences.resetOrder() }
                        .controlSize(.small)
                }
                .padding(.top, 4)
            }
        }
    }

    private func engineRow(index: Int, kind: EngineKind) -> some View {
        HStack(spacing: 10) {
            Text("\(index + 1)")
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundStyle(.secondary)
                .frame(width: 16)
                .accessibilityLabel("Vị trí \(index + 1)")
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(kind.displayName).font(.system(size: 13, weight: .medium))
                    if kind.requiresAPIKey {
                        keyStatus(kind)
                    }
                }
                Text(kind.detail)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            moveButton(
                kind: kind,
                offset: -1,
                symbol: "chevron.up",
                label: "Đưa \(kind.displayName) lên",
                disabled: index == 0
            )
            moveButton(
                kind: kind,
                offset: 1,
                symbol: "chevron.down",
                label: "Đưa \(kind.displayName) xuống",
                disabled: index == preferences.engineOrder.count - 1
            )
        }
        .padding(.vertical, 4)
        .padding(.horizontal, 8)
        .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 8))
    }

    /// Trạng thái key bằng cả icon lẫn chữ, không chỉ một chấm màu 6pt.
    private func keyStatus(_ kind: EngineKind) -> some View {
        let hasKey = !(storedKeys[kind] ?? "").isEmpty
        return Label(
            hasKey ? "có key" : "thiếu key",
            systemImage: hasKey ? "checkmark.circle.fill" : "exclamationmark.triangle.fill"
        )
        .font(.system(size: 10, weight: .medium))
        .foregroundStyle(hasKey ? AnyShapeStyle(.secondary) : AnyShapeStyle(Color.orange))
    }

    /// Nút mũi tên tối thiểu 22pt để bấm được, kèm nhãn cho VoiceOver.
    private func moveButton(
        kind: EngineKind,
        offset: Int,
        symbol: String,
        label: String,
        disabled: Bool
    ) -> some View {
        Button { preferences.move(kind, by: offset) } label: {
            Image(systemName: symbol)
                .frame(width: 22, height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .disabled(disabled)
        .help(label)
        .accessibilityLabel(label)
    }
}
