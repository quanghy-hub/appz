import AppKit
import SwiftUI

/// The editable text view behind the search field.
///
/// SwiftUI's `TextField` only pushes committed text into its binding. Input
/// methods such as VietTelex keep what the user is composing in the field
/// editor as marked text until a word boundary is reached, so the binding stayed
/// empty while the user typed and app search returned nothing. `didChangeText()`
/// also fires for marked text, which keeps `onTextChange` in sync during
/// composition.
final class SearchTextView: NSTextView {
    var onTextChange: ((String) -> Void)?

    override func didChangeText() {
        super.didChangeText()

        // The launcher only ever needs a single line; pasted line breaks would
        // make the query invisible past the first line.
        let sanitized = string
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "\t", with: " ")
        if sanitized != string {
            string = sanitized
        }

        onTextChange?(string)
    }
}

/// AppKit-backed search field with a plain look, wired for live IME composition.
struct SearchTextField: NSViewRepresentable {
    @Binding var text: String
    let placeholder: String
    var fontSize: CGFloat = 22

    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.hasVerticalScroller = false
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true

        // The document view is not resized by the scroll view, so give it a
        // real single-line height or the text and caret render clipped away.
        let textView = SearchTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 30))
        textView.delegate = context.coordinator
        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.drawsBackground = false
        textView.focusRingType = .none
        textView.font = .systemFont(ofSize: fontSize)
        textView.textColor = .labelColor
        textView.insertionPointColor = .labelColor
        textView.textContainerInset = NSSize(width: 0, height: 2)
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isContinuousSpellCheckingEnabled = false
        textView.isGrammarCheckingEnabled = false
        textView.usesFindBar = false
        textView.isVerticallyResizable = false
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.lineFragmentPadding = 0
        textView.setAccessibilityLabel(placeholder)
        textView.setAccessibilityRole(.textField)
        textView.setAccessibilitySubrole(.searchField)

        textView.onTextChange = { [weak coordinator = context.coordinator] value in
            coordinator?.textChanged(value)
        }
        context.coordinator.textView = textView

        scrollView.documentView = textView
        DispatchQueue.main.async { [weak textView, weak coordinator = context.coordinator] in
            guard let textView, let window = textView.window else { return }
            coordinator?.observeKeyWindow(of: textView)
            window.makeFirstResponder(textView)
        }
        return scrollView
    }

    func updateNSView(_: NSScrollView, context: Context) {
        guard let textView = context.coordinator.textView else { return }
        context.coordinator.observeKeyWindow(of: textView)
        // Never fight the input method while it is composing.
        guard !textView.hasMarkedText(), textView.string != text else { return }
        textView.string = text
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        weak var textView: SearchTextView?
        private let text: Binding<String>
        private nonisolated(unsafe) var keyObserver: NSObjectProtocol?

        init(text: Binding<String>) {
            self.text = text
            super.init()
        }

        /// Registers the become-key observer scoped to the `SearchPanel` hosting this
        /// field (the panel is only known once the text view is in a window), so other
        /// windows becoming key never steal the search field's focus handling.
        func observeKeyWindow(of textView: SearchTextView) {
            guard keyObserver == nil, let panel = textView.window as? SearchPanel else { return }
            keyObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.didBecomeKeyNotification,
                object: panel,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, let textView = self.textView, let window = textView.window else { return }
                    window.makeFirstResponder(textView)
                }
            }
        }

        deinit {
            if let keyObserver {
                NotificationCenter.default.removeObserver(keyObserver)
            }
        }

        func textChanged(_ value: String) {
            guard text.wrappedValue != value else { return }
            text.wrappedValue = value
        }
    }
}
