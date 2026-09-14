import AppKit
import AppzHotKey
import MacMouseCore
import UniformTypeIdentifiers

@MainActor
final class ActionPickerContentController: NSViewController, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate {
    private let completion: @MainActor (UserAction?) -> Void
    private let searchField = NSSearchField()
    private let tableView = NSTableView()
    private let scrollView = NSScrollView()
    private var filteredDefinitions = ActionLibrary.shared.definitions

    var closeWindow: (() -> Void)?

    init(completion: @escaping @MainActor (UserAction?) -> Void) {
        self.completion = completion
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func loadView() {
        view = NSView()
        build()
        reloadActions()
    }

    func numberOfRows(in _: NSTableView) -> Int {
        filteredDefinitions.count
    }

    func tableView(_: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard filteredDefinitions.indices.contains(row) else {
            return nil
        }

        let definition = filteredDefinitions[row]
        let identifier = tableColumn?.identifier.rawValue ?? "cell"
        let cell = NSTableCellView()
        let text: String = switch identifier {
        case "category":
            definition.category.rawValue
        case "shortcut":
            definition.defaultShortcut?.displayString ?? "System"
        default:
            definition.name
        }

        let label = NSTextField(labelWithString: text)
        label.lineBreakMode = .byTruncatingTail
        label.translatesAutoresizingMaskIntoConstraints = false
        if identifier != "name" {
            label.textColor = .secondaryLabelColor
            label.font = .systemFont(ofSize: 12)
        }

        cell.addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 6),
            label.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -6),
            label.centerYAnchor.constraint(equalTo: cell.centerYAnchor)
        ])
        return cell
    }

    func tableViewSelectionDidChange(_: Notification) {
        updateChooseButtonState()
    }

    func controlTextDidChange(_: Notification) {
        reloadActions()
    }

    @objc private func chooseSelectedAction() {
        let row = tableView.selectedRow
        guard filteredDefinitions.indices.contains(row) else {
            return
        }

        completion(.catalogAction(actionId: filteredDefinitions[row].id))
        closeWindow?()
    }

    @objc private func recordCustomShortcut() {
        AppzShortcutRecorderWindowController.show { [weak self] appzShortcut in
            guard let self, let appzShortcut else {
                return
            }
            let shortcut = appzShortcut.toKeyboardShortcut
            self.completion(.customShortcut(shortcut))
            self.closeWindow?()
        }
    }

    @objc private func openAppAction() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.applicationBundle]
        panel.allowsMultipleSelection = false
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        guard panel.runModal() == .OK,
              let url = panel.url,
              let bundle = Bundle(url: url),
              let bundleIdentifier = bundle.bundleIdentifier
        else {
            return
        }

        let displayName = bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
            ?? bundle.object(forInfoDictionaryKey: "CFBundleName") as? String
            ?? url.deletingPathExtension().lastPathComponent
        completion(.openApp(bundleIdentifier: bundleIdentifier, displayName: displayName))
        closeWindow?()
    }

    @objc private func openURLAction() {
        guard let value = promptString(title: "Open URL", placeholder: "https://example.com") else {
            return
        }
        completion(.openURL(value))
        closeWindow?()
    }

    @objc private func shellCommandAction() {
        guard let value = promptString(title: "Run Script", placeholder: "say hello") else {
            return
        }
        completion(.shellCommand(value))
        closeWindow?()
    }

    @objc private func clearAction() {
        completion(nil)
        closeWindow?()
    }

    @objc private func cancel() {
        closeWindow?()
    }

    private lazy var chooseButton: NSButton = {
        let button = NSButton(title: "Choose", target: self, action: #selector(chooseSelectedAction))
        button.bezelStyle = .rounded
        button.isEnabled = false
        return button
    }()

    private func build() {
        let title = NSTextField(labelWithString: "Choose Action")
        title.font = .boldSystemFont(ofSize: 20)

        searchField.placeholderString = "Search action..."
        searchField.delegate = self

        let nameColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("name"))
        nameColumn.title = "Action"
        nameColumn.width = 180
        let categoryColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("category"))
        categoryColumn.title = "Category"
        categoryColumn.width = 110
        let shortcutColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("shortcut"))
        shortcutColumn.title = "Default"
        shortcutColumn.width = 110

        tableView.addTableColumn(nameColumn)
        tableView.addTableColumn(categoryColumn)
        tableView.addTableColumn(shortcutColumn)
        tableView.headerView = nil
        tableView.rowHeight = 30
        tableView.delegate = self
        tableView.dataSource = self
        tableView.doubleAction = #selector(chooseSelectedAction)
        tableView.target = self

        scrollView.documentView = tableView
        scrollView.hasVerticalScroller = true
        scrollView.borderType = .bezelBorder

        let customButton = NSButton(title: "Record Shortcut...", target: self, action: #selector(recordCustomShortcut))
        let appButton = NSButton(title: "Open App...", target: self, action: #selector(openAppAction))
        let urlButton = NSButton(title: "Open URL...", target: self, action: #selector(openURLAction))
        let scriptButton = NSButton(title: "Run Script...", target: self, action: #selector(shellCommandAction))
        let clearButton = NSButton(title: "Clear Action", target: self, action: #selector(clearAction))
        let cancelButton = NSButton(title: "Cancel", target: self, action: #selector(cancel))

        let spacer1 = NSView()
        spacer1.translatesAutoresizingMaskIntoConstraints = false
        let row1 = NSStackView(views: [customButton, appButton, urlButton, scriptButton, spacer1])
        row1.orientation = .horizontal
        row1.alignment = .centerY
        row1.spacing = 8
        spacer1.setContentHuggingPriority(.defaultLow, for: .horizontal)

        let spacer2 = NSView()
        spacer2.translatesAutoresizingMaskIntoConstraints = false
        let row2 = NSStackView(views: [clearButton, spacer2, cancelButton, chooseButton])
        row2.orientation = .horizontal
        row2.alignment = .centerY
        row2.spacing = 8
        spacer2.setContentHuggingPriority(.defaultLow, for: .horizontal)

        let bottom = NSStackView(views: [row1, row2])
        bottom.orientation = .vertical
        bottom.spacing = 8

        let stack = NSStackView(views: [title, searchField, scrollView, bottom])
        stack.orientation = .vertical
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 18),
            stack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -18),
            stack.topAnchor.constraint(equalTo: view.topAnchor, constant: 18),
            stack.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -18),
            scrollView.heightAnchor.constraint(equalToConstant: 360),
            scrollView.leadingAnchor.constraint(equalTo: stack.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: stack.trailingAnchor),
            searchField.leadingAnchor.constraint(equalTo: stack.leadingAnchor),
            searchField.trailingAnchor.constraint(equalTo: stack.trailingAnchor),
            bottom.leadingAnchor.constraint(equalTo: stack.leadingAnchor),
            bottom.trailingAnchor.constraint(equalTo: stack.trailingAnchor),
            row1.leadingAnchor.constraint(equalTo: bottom.leadingAnchor),
            row1.trailingAnchor.constraint(equalTo: bottom.trailingAnchor),
            row2.leadingAnchor.constraint(equalTo: bottom.leadingAnchor),
            row2.trailingAnchor.constraint(equalTo: bottom.trailingAnchor)
        ])
    }

    private func reloadActions() {
        filteredDefinitions = ActionLibrary.shared.search(searchField.stringValue)
        tableView.reloadData()
        if !filteredDefinitions.isEmpty {
            tableView.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
        }
        updateChooseButtonState()
    }

    private func updateChooseButtonState() {
        chooseButton.isEnabled = filteredDefinitions.indices.contains(tableView.selectedRow)
    }

    private func promptString(title: String, placeholder: String) -> String? {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = "Enter a value for this action."
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")

        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 360, height: 24))
        field.placeholderString = placeholder
        alert.accessoryView = field

        guard alert.runModal() == .alertFirstButtonReturn else {
            return nil
        }

        let value = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }
}

private extension AppzShortcut {
    var toKeyboardShortcut: KeyboardShortcut {
        let mods: [KeyModifier] = modifiers.compactMap { KeyModifier(rawValue: $0.rawValue) }
        return KeyboardShortcut(modifiers: mods, keyCode: keyCode, keyLabel: keyLabel)
    }
}
