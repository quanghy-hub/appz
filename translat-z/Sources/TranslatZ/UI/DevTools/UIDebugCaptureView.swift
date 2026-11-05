import AppKit
import SwiftUI

struct UIDebugCaptureView: View {
    @ObservedObject var store: ClipboardHistoryStore
    @ObservedObject var clipboardManager: ClipboardManager
    weak var panel: NSPanel?

    @MacroFreeState private var capturedImage: NSImage?
    @MacroFreeState private var issues: [UIDebugIssue] = [UIDebugIssue(number: 1)]
    @MacroFreeState private var selectedIssueID: UUID?
    @MacroFreeState private var activeMessage = ""
    @MacroFreeState private var isCapturing = false

    init(
        store: ClipboardHistoryStore,
        clipboardManager: ClipboardManager,
        panel: NSPanel?,
        initialImage: NSImage? = nil
    ) {
        self.store = store
        self.clipboardManager = clipboardManager
        self.panel = panel
        _capturedImage = MacroFreeState(wrappedValue: initialImage)
        let firstIssue = UIDebugIssue(number: 1)
        _issues = MacroFreeState(wrappedValue: [firstIssue])
        _selectedIssueID = MacroFreeState(wrappedValue: firstIssue.id)
        _activeMessage = MacroFreeState(wrappedValue: initialImage != nil ? "Captured" : "")
        _isCapturing = MacroFreeState(wrappedValue: false)
    }

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            Divider()

            HStack(spacing: 0) {
                previewPane
                Divider()
                issuePane
            }
        }
        .frame(minWidth: 820, minHeight: 520)
        .onAppear {
            if selectedIssueID == nil {
                selectedIssueID = issues.first?.id
            }
        }
    }

    private var toolbar: some View {
        HStack(spacing: 8) {
            captureButton(.region)
            captureButton(.window)

            Button(action: addIssue) {
                Label("Add", systemImage: "plus")
            }

            Button(action: removeSelectedIssue) {
                Label("Remove", systemImage: "trash")
            }
            .disabled(selectedIssueID == nil || issues.count <= 1)

            Spacer()

            if !activeMessage.isEmpty {
                Text(activeMessage)
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }

            Button(action: copyCompositeToClipboard) {
                Label("Copy to Clipboard", systemImage: "doc.on.clipboard")
            }
            .keyboardShortcut(.return, modifiers: [.command])
            .disabled(capturedImage == nil)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    private func captureButton(_ source: UIDebugCaptureSource) -> some View {
        Button { captureUI(from: source) } label: {
            Label(source.toolbarTitle, systemImage: source.systemImage)
        }
        .disabled(isCapturing)
    }

    private var previewPane: some View {
        UIDebugCapturePreview(
            image: capturedImage,
            issues: $issues,
            selectedIssueID: $selectedIssueID
        )
        .frame(minWidth: 460, maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var issuePane: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text("Issues")
                    .font(.system(size: 13, weight: .semibold))

                Spacer()

                Text("\(issues.count)")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(.secondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Color.primary.opacity(0.06))
                    .cornerRadius(5)
            }

            issueSelector

            selectedIssueEditor

            Text("Drag a box, or click two corners.")
                .font(.system(size: 10))
                .foregroundColor(.secondary)
                .lineLimit(1)

            Spacer(minLength: 0)
        }
        .frame(width: 280)
        .padding(10)
        .background(Color(nsColor: .controlBackgroundColor))
    }

    private var issueSelector: some View {
        ScrollView {
            LazyVStack(spacing: 6) {
                ForEach(issues) { issue in
                    Button {
                        selectedIssueID = issue.id
                    } label: {
                        HStack(spacing: 8) {
                            Text("#\(issue.number)")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(selectedIssueID == issue.id ? .white : .red)
                                .frame(width: 30, height: 22)
                                .background(selectedIssueID == issue.id ? Color.red : Color.red.opacity(0.12))
                                .cornerRadius(5)

                            Text(issue.note.isEmpty ? "Issue \(issue.number)" : issue.note)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundColor(.primary)
                                .lineLimit(1)

                            Spacer()
                        }
                        .padding(.horizontal, 7)
                        .padding(.vertical, 5)
                        .background(selectedIssueID == issue.id ? Color.accentColor.opacity(0.12) : Color.primary.opacity(0.035))
                        .cornerRadius(6)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 1)
        }
        .frame(height: min(CGFloat(max(issues.count, 1)) * 36, 124))
    }

    @ViewBuilder
    private var selectedIssueEditor: some View {
        if let binding = selectedIssueBinding {
            UIDebugIssueEditor(
                issue: binding
            )
        } else {
            Text("Select an issue")
                .font(.system(size: 12))
                .foregroundColor(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var selectedIssueBinding: Binding<UIDebugIssue>? {
        guard let selectedIssueID,
              issues.contains(where: { $0.id == selectedIssueID })
        else {
            return nil
        }

        return Binding(
            get: {
                issues.first(where: { $0.id == selectedIssueID }) ?? UIDebugIssue(number: 1)
            },
            set: { updated in
                if let index = issues.firstIndex(where: { $0.id == selectedIssueID }) {
                    issues[index] = updated
                }
            }
        )
    }

    private func captureUI(from source: UIDebugCaptureSource) {
        guard !isCapturing else { return }
        isCapturing = true
        activeMessage = "Capturing..."

        Task {
            await MainActor.run {
                panel?.orderOut(nil)
            }

            try? await Task.sleep(nanoseconds: 120_000_000)
            let capture = await source.captureContent()

            await MainActor.run {
                panel?.makeKeyAndOrderFront(nil)
                NSApp.activateApp()

                isCapturing = false
                guard let capture else {
                    activeMessage = "Capture canceled"
                    NSSound.beep()
                    return
                }

                capturedImage = capture.image
                activeMessage = "Captured"
                if issues.isEmpty {
                    issues = [UIDebugIssue(number: 1)]
                }
                selectedIssueID = issues.first?.id
            }
        }
    }

    private func addIssue() {
        let nextIssue = UIDebugIssue(number: (issues.map(\.number).max() ?? 0) + 1)
        issues.append(nextIssue)
        selectedIssueID = nextIssue.id
    }

    private func removeSelectedIssue() {
        guard let selectedIssueID,
              issues.count > 1 else { return }
        issues.removeAll { $0.id == selectedIssueID }
        renumberIssues()
        self.selectedIssueID = issues.first?.id
    }

    private func copyCompositeToClipboard() {
        guard let capturedImage else { return }
        let orderedIssues = issues
            .filter { $0.hasVisibleMetadata || $0.normalizedRect != nil }
            .sorted { $0.number < $1.number }
        let draft = UIDebugCaptureDraft(image: capturedImage, issues: orderedIssues.isEmpty ? issues : orderedIssues)

        guard let rendered = UIDebugCompositeRenderer.renderPNG(draft: draft) else {
            activeMessage = "Copy failed"
            NSSound.beep()
            return
        }

        let content = ClipboardContent.image(rendered.image, rendered.data)
        clipboardManager.writeToClipboard(content)
        store.add(content)
        activeMessage = "Copied"
    }

    private func renumberIssues() {
        for index in issues.indices {
            issues[index].number = index + 1
        }
    }
}
