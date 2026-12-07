import AppKit
import AppzHotKey
import TapMouseCore
import UniformTypeIdentifiers

@MainActor
final class ActionPickerContentController: NSViewController, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate {
    private let completion: @MainActor (UserAction?) -> Void
    let searchField = NSSearchField()
    private let tableView = NSTableView()
    private let scrollView = NSScrollView()
    private(set) var filteredDefinitions = ActionLibrary.shared.definitions
    private let scheduler: any Scheduler
    private var pendingSearchTask: ScheduledTask?
    private(set) var reloadCount: Int = 0
    private var didFinish = false

    var closeWindow: (() -> Void)?
    var onCancel: (@MainActor () -> Void)?

    init(
        scheduler: any Scheduler = MainQueueScheduler.shared,
        onCancel: (@MainActor () -> Void)? = nil,
        completion: @escaping @MainActor (UserAction?) -> Void
    ) {
        self.scheduler = scheduler
        self.onCancel = onCancel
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

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard filteredDefinitions.indices.contains(row) else {
            return nil
        }

        let definition = filteredDefinitions[row]
        let identifier = tableColumn?.identifier.rawValue ?? "cell"
        let itemId = NSUserInterfaceItemIdentifier(identifier)

        let cell: NSTableCellView
        if let reused = tableView.makeView(withIdentifier: itemId, owner: self) as? NSTableCellView {
            cell = reused
        } else {
            let newCell = NSTableCellView()
            newCell.identifier = itemId
            let label = NSTextField(labelWithString: "")
            label.lineBreakMode = .byTruncatingTail
            label.translatesAutoresizingMaskIntoConstraints = false
            if identifier != "name" {
                label.textColor = .secondaryLabelColor
                label.font = .systemFont(ofSize: 12)
            }
            newCell.textField = label
            newCell.addSubview(label)
            NSLayoutConstraint.activate([
                label.leadingAnchor.constraint(equalTo: newCell.leadingAnchor, constant: 6),
                label.trailingAnchor.constraint(equalTo: newCell.trailingAnchor, constant: -6),
                label.centerYAnchor.constraint(equalTo: newCell.centerYAnchor)
            ])
            cell = newCell
        }

        let text: String = switch identifier {
        case "category":
            categoryDisplayName(definition.category)
        case "shortcut":
            definition.defaultShortcut?.displayString ?? "Hệ thống"
        default:
            definition.name
        }

        cell.textField?.stringValue = text
        return cell
    }

    func tableViewSelectionDidChange(_: Notification) {
        updateChooseButtonState()
    }

    private func categoryDisplayName(_ category: ActionCategory) -> String {
        switch category {
        case .common: "Phổ biến"
        case .tabs: "Trình duyệt / Tab"
        case .macOSGestures: "Cử chỉ macOS"
        case .windowControl: "Điều khiển cửa sổ"
        case .system: "Hệ thống"
        case .media: "Đa phương tiện"
        case .app: "Ứng dụng"
        case .script: "Tập lệnh"
        case .navigation: "Điều hướng"
        }
    }

    func controlTextDidChange(_: Notification) {
        pendingSearchTask?.cancel()
        pendingSearchTask = scheduler.schedule(after: 0.150) { [weak self] in
            self?.reloadActions()
        }
    }

    @objc private func handleTableDoubleClick() {
        guard let row = validPickerClickedRow(tableView.clickedRow, totalRows: filteredDefinitions.count) else {
            return
        }

        didFinish = true
        completion(.catalogAction(actionId: filteredDefinitions[row].id))
        closeWindow?()
    }

    @objc private func chooseSelectedAction() {
        let row = tableView.selectedRow
        guard filteredDefinitions.indices.contains(row) else {
            return
        }

        didFinish = true
        completion(.catalogAction(actionId: filteredDefinitions[row].id))
        closeWindow?()
    }

    @objc private func recordCustomShortcut() {
        AppzShortcutRecorderWindowController.show { [weak self] appzShortcut in
            guard let self, let appzShortcut else {
                return
            }
            let shortcut = appzShortcut.arrowNormalized
            self.didFinish = true
            self.completion(.customShortcut(shortcut))
            self.closeWindow?()
        }
    }

    @objc private func openAppAction() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.applicationBundle]
        panel.allowsMultipleSelection = false
        panel.directoryURL = URL(fileURLWithPath: "/Applications")

        let handleResponse: @MainActor (NSApplication.ModalResponse) -> Void = { [weak self] response in
            guard let self,
                  response == .OK,
                  let url = panel.url,
                  let bundle = Bundle(url: url),
                  let bundleIdentifier = bundle.bundleIdentifier
            else {
                return
            }

            let displayName = bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
                ?? bundle.object(forInfoDictionaryKey: "CFBundleName") as? String
                ?? url.deletingPathExtension().lastPathComponent
            self.didFinish = true
            self.completion(.openApp(bundleIdentifier: bundleIdentifier, displayName: displayName))
            self.closeWindow?()
        }

        if let window = view.window {
            panel.beginSheetModal(for: window, completionHandler: handleResponse)
        } else {
            let response = panel.runModal()
            handleResponse(response)
        }
    }

    @objc private func openURLAction() {
        promptString(title: "Mở URL", placeholder: "https://example.com") { [weak self] value in
            guard let self, let value else {
                return
            }
            self.didFinish = true
            self.completion(.openURL(value))
            self.closeWindow?()
        }
    }

    @objc private func shellCommandAction() {
        promptString(title: "Chạy tập lệnh", placeholder: "say hello") { [weak self] value in
            guard let self, let value else {
                return
            }
            self.didFinish = true
            self.completion(.shellCommand(value))
            self.closeWindow?()
        }
    }

    @objc func cancel() {
        guard !didFinish else { return }
        didFinish = true
        onCancel?()
        closeWindow?()
    }

    func handleWindowClose() {
        guard !didFinish else { return }
        didFinish = true
        onCancel?()
    }

    private lazy var chooseButton: NSButton = {
        let button = NSButton(title: "Chọn", target: self, action: #selector(chooseSelectedAction))
        button.bezelStyle = .rounded
        button.isEnabled = false
        return button
    }()

    private func configureTableView() {
        let nameColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("name"))
        nameColumn.title = "Hành động"
        nameColumn.width = 180
        let categoryColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("category"))
        categoryColumn.title = "Danh mục"
        categoryColumn.width = 110
        let shortcutColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("shortcut"))
        shortcutColumn.title = "Mặc định"
        shortcutColumn.width = 110

        tableView.addTableColumn(nameColumn)
        tableView.addTableColumn(categoryColumn)
        tableView.addTableColumn(shortcutColumn)
        tableView.headerView = nil
        tableView.rowHeight = 30
        tableView.delegate = self
        tableView.dataSource = self
        tableView.doubleAction = #selector(handleTableDoubleClick)
        tableView.target = self

        scrollView.documentView = tableView
        scrollView.hasVerticalScroller = true
        scrollView.borderType = .bezelBorder
    }

    private func build() {
        let title = NSTextField(labelWithString: "Chọn hành động")
        title.font = .boldSystemFont(ofSize: 20)

        searchField.placeholderString = "Tìm kiếm hành động..."
        searchField.delegate = self

        configureTableView()

        let customButton = NSButton(title: "Ghi phím tắt...", target: self, action: #selector(recordCustomShortcut))
        let appButton = NSButton(title: "Mở ứng dụng...", target: self, action: #selector(openAppAction))
        let urlButton = NSButton(title: "Mở URL...", target: self, action: #selector(openURLAction))
        let scriptButton = NSButton(title: "Chạy tập lệnh...", target: self, action: #selector(shellCommandAction))
        let cancelButton = NSButton(title: "Huỷ", target: self, action: #selector(cancel))
        cancelButton.keyEquivalent = "\u{1b}"

        let spacer1 = NSView()
        spacer1.translatesAutoresizingMaskIntoConstraints = false
        let row1 = NSStackView(views: [customButton, appButton, urlButton, scriptButton, spacer1])
        row1.orientation = .horizontal
        row1.alignment = .centerY
        row1.spacing = 8
        spacer1.setContentHuggingPriority(.defaultLow, for: .horizontal)

        let spacer2 = NSView()
        spacer2.translatesAutoresizingMaskIntoConstraints = false
        let row2 = NSStackView(views: [spacer2, cancelButton, chooseButton])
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
        reloadCount += 1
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

    private func promptString(
        title: String,
        placeholder: String,
        completion: @escaping @MainActor (String?) -> Void
    ) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = "Nhập giá trị cho hành động này."
        alert.addButton(withTitle: "Lưu")
        alert.addButton(withTitle: "Huỷ")

        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 360, height: 24))
        field.placeholderString = placeholder
        alert.accessoryView = field

        let handleResponse: @MainActor (NSApplication.ModalResponse) -> Void = { response in
            guard response == .alertFirstButtonReturn else {
                completion(nil)
                return
            }

            let value = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            completion(value.isEmpty ? nil : value)
        }

        if let window = view.window {
            alert.beginSheetModal(for: window, completionHandler: handleResponse)
        } else {
            let response = alert.runModal()
            handleResponse(response)
        }
    }
}

func validPickerClickedRow(_ clickedRow: Int, totalRows: Int) -> Int? {
    guard clickedRow >= 0, clickedRow < totalRows else {
        return nil
    }
    return clickedRow
}
