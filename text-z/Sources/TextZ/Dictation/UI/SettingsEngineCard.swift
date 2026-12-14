import AppzUI
import SwiftUI

// MARK: - Card thứ tự engine

// Tách khỏi DictationSettingsView.swift cho gọn (giới hạn độ dài type body), dùng chung state của DictationSettingsView.

extension DictationSettingsView {
    var engineSection: some View {
        AppzSettingsCard(title: L10n.string("dictation.engine.orderTitle"), icon: "arrow.up.arrow.down") {
            VStack(alignment: .leading, spacing: AppzSettingsMetrics.rowSpacing) {
                ForEach(Array(preferences.engineOrder.enumerated()), id: \.element) { index, kind in
                    engineRow(index: index, kind: kind)
                }

                engineLegend

                HStack {
                    Toggle(L10n.string("dictation.engine.autoFallbackToggle"), isOn: $preferences.autoFallback)
                        .toggleStyle(.checkbox)
                    Spacer()
                    Button(L10n.string("dictation.engine.resetButton")) { preferences.resetOrder() }
                        .controlSize(.small)
                }
                .padding(.top, AppzSettingsMetrics.rowSpacing / 2)
            }
        }
    }

    private func engineRow(index: Int, kind: EngineKind) -> some View {
        AppzSettingsRow(title: "\(index + 1). \(kind.displayName)", subtitle: kind.detail) {
            HStack(spacing: AppzSettingsMetrics.rowSpacing) {
                if kind.requiresAPIKey {
                    keyStatus(kind)
                }
                moveButton(
                    kind: kind,
                    offset: -1,
                    symbol: "chevron.up",
                    label: L10n.format("dictation.engine.moveUpFormat", kind.displayName),
                    disabled: index == 0
                )
                moveButton(
                    kind: kind,
                    offset: 1,
                    symbol: "chevron.down",
                    label: L10n.format("dictation.engine.moveDownFormat", kind.displayName),
                    disabled: index == preferences.engineOrder.count - 1
                )
            }
        }
    }

    /// Trạng thái key bằng cả chấm màu lẫn chữ, không chỉ dựa vào màu.
    /// Engine thiếu key bị ``DictationPreferences/resolvedOrder(hasKey:)`` loại khỏi lượt chạy nên ghi rõ "sẽ bỏ qua".
    private func keyStatus(_ kind: EngineKind) -> some View {
        let hasKey = !(storedKeys[kind] ?? "").isEmpty
        return HStack(spacing: AppzSettingsMetrics.rowSpacing / 2) {
            Circle()
                .fill(hasKey ? Color.green : Color.orange)
                .frame(width: DictationMetrics.statusDotSize, height: DictationMetrics.statusDotSize)
                .accessibilityHidden(true)
            Text(hasKey ? L10n.string("dictation.engine.hasKey") : L10n.string("dictation.engine.missingKey"))
        }
        .font(.caption2.weight(.medium))
        .foregroundStyle(hasKey ? AnyShapeStyle(.secondary) : AnyShapeStyle(Color.orange))
        .fixedSize()
    }

    /// Chú giải chấm trạng thái: xanh là chạy được, cam là bị bỏ qua.
    private var engineLegend: some View {
        HStack(spacing: AppzSettingsMetrics.rowSpacing + 4) {
            legendItem(color: .green, text: L10n.string("dictation.engine.hasKey"))
            legendItem(color: .orange, text: L10n.string("dictation.engine.missingKey"))
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(L10n.string("dictation.engine.legendAccessibilityLabel"))
    }

    private func legendItem(color: Color, text: String) -> some View {
        HStack(spacing: AppzSettingsMetrics.rowSpacing / 2) {
            Circle()
                .fill(color)
                .frame(width: DictationMetrics.statusDotSize, height: DictationMetrics.statusDotSize)
                .accessibilityHidden(true)
            Text(text)
        }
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
                .frame(width: DictationMetrics.engineMoveButtonSize, height: DictationMetrics.engineMoveButtonSize)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .disabled(disabled)
        .help(label)
        .accessibilityLabel(label)
    }
}
