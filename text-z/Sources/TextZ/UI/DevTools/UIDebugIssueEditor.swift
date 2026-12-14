#if DEBUG
    import SwiftUI

    struct UIDebugIssueEditor: View {
        @Binding var issue: UIDebugIssue

        var body: some View {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 8) {
                    Text("Issue \(issue.number)")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.primary)

                    Spacer()
                }

                field("Note", text: $issue.note)
            }
            .padding(9)
            .background(Color.primary.opacity(0.045))
            .cornerRadius(7)
        }

        private func field(_ title: String, text: Binding<String>) -> some View {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(.secondary)

                TextEditor(text: text)
                    .font(.system(size: 11))
                    .frame(minHeight: 180, maxHeight: .infinity)
                    .scrollContentBackground(.hidden)
                    .background(Color(nsColor: .textBackgroundColor))
                    .cornerRadius(5)
            }
        }
    }
#endif
