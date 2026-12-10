import AppzUI
import SwiftUI

struct MusicBlockerSectionView: View {
    @EnvironmentObject private var musicBlockerVM: MusicBlockerViewModel
    @State private var isConfirmingEnable = false
    @State private var isEditingReplacement = false
    @State private var clearError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            AppzSectionHeader(title: "Chặn nhạc")

            HStack(spacing: 8) {
                Toggle("Chặn Apple Music / iTunes", isOn: enabledBinding)
                    .toggleStyle(.checkbox)

                Spacer()

                if musicBlockerVM.isEnabled {
                    Button(musicBlockerVM.replacement.isEmpty ? "Đặt ứng dụng thay thế..." : "Thay đổi...") {
                        isEditingReplacement = true
                    }
                    .controlSize(.small)

                    if !musicBlockerVM.replacement.isEmpty {
                        Button("Xoá") {
                            // G7: surface failure instead of silently discarding the Result
                            if case let .failure(error) = musicBlockerVM.saveReplacement("") {
                                clearError = error.localizedDescription
                            } else {
                                clearError = nil
                            }
                        }
                        .controlSize(.small)
                    }
                }
            }

            if musicBlockerVM.isEnabled {
                if !musicBlockerVM.replacement.isEmpty {
                    Text("Mở thay thế: \(musicBlockerVM.replacement)")
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                Text(musicBlockerVM.status)
                    .foregroundStyle(musicBlockerVM.hasError ? Color.red : Color.secondary)
                if let clearError {
                    Text(clearError)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }
        }
        .font(.subheadline)
        .alert("Bật chặn nhạc?", isPresented: $isConfirmingEnable) {
            Button("Bật") {
                musicBlockerVM.isEnabled = true
            }
            Button("Huỷ", role: .cancel) {}
        } message: {
            Text(
                "Apple Music hoặc iTunes sẽ bị đóng khi được phát hiện. Ứng dụng thay thế đã đặt chỉ mở sau khi ứng dụng bị chặn đã dừng."
            )
        }
        .sheet(isPresented: $isEditingReplacement) {
            MusicReplacementEditor(initialValue: musicBlockerVM.replacement) { value in
                musicBlockerVM.saveReplacement(value)
            }
        }
    }

    private var enabledBinding: Binding<Bool> {
        Binding(
            get: { musicBlockerVM.isEnabled },
            set: { newValue in
                if newValue {
                    isConfirmingEnable = true
                } else {
                    musicBlockerVM.isEnabled = false
                }
            }
        )
    }
}

private struct MusicReplacementEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var value: String
    @State private var validationMessage: String?

    let onSave: (String) -> Result<Void, MusicReplacement.ValidationError>

    init(
        initialValue: String,
        onSave: @escaping (String) -> Result<Void, MusicReplacement.ValidationError>
    ) {
        _value = State(initialValue: initialValue)
        self.onSave = onSave
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Ứng dụng hoặc trang web thay thế")
                .font(.headline)
            Text("Dùng đường dẫn .app tuyệt đối hoặc URL http/https.")
                .font(.caption)
                .foregroundStyle(.secondary)
            TextField("/Applications/Spotify.app hoặc https://...", text: $value)
                .textFieldStyle(.roundedBorder)
                .frame(width: AppzPanelMetrics.compactDialogWidth)

            if let validationMessage {
                Text(validationMessage)
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            HStack {
                Spacer()
                Button("Huỷ", role: .cancel) {
                    dismiss()
                }
                Button("Lưu") {
                    save()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(AppzPanelMetrics.sheetContentPadding)
    }

    private func save() {
        switch onSave(value) {
        case .success:
            dismiss()
        case let .failure(error):
            validationMessage = error.localizedDescription
        }
    }
}
