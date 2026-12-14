#if DEBUG
    import AppKit

    struct UIDebugIssue: Identifiable, Equatable {
        let id: UUID
        var number: Int
        var normalizedRect: CGRect?
        var note: String

        init(
            id: UUID = UUID(),
            number: Int,
            normalizedRect: CGRect? = nil,
            note: String = ""
        ) {
            self.id = id
            self.number = number
            self.normalizedRect = normalizedRect
            self.note = note
        }

        var hasVisibleMetadata: Bool {
            !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    struct UIDebugCaptureDraft {
        var image: NSImage
        var issues: [UIDebugIssue]
    }
#endif
