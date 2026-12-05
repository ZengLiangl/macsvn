import AppKit

/// 增强版提交窗口：支持中文彩色状态、相对路径、全选/反选、双击预览差异、勾选未跟踪文件自动 add 后提交。
final class CommitWindow: NSWindowController, NSTableViewDataSource, NSTableViewDelegate, NSTextViewDelegate {
    private let rootPath: String
    private let entries: [StatusEntry]
    private var checks: [Bool]
    private let history: [String]
    private let onDiff: ((StatusEntry) -> Void)?
    private let onCommit: (String, [String], [String]) -> Void
    private let table = NSTableView()
    private let message = NSTextView()
    private let button = NSButton(title: "提交", target: nil, action: nil)
    private let hintLabel = NSTextField(labelWithString: "")

    init(
        rootPath: String,
        entries: [StatusEntry],
        history: [String],
        onDiff: ((StatusEntry) -> Void)? = nil,
        onCommit: @escaping (_ message: String, _ pathsToCommit: [String], _ unversionedToAdd: [String]) -> Void
    ) {
        self.rootPath = PathID.normalize(rootPath)
        self.entries = entries
        self.history = history
        self.onDiff = onDiff
        self.onCommit = onCommit
        // 冲突与未跟踪默认不勾选；勾选未跟踪项会在提交前自动执行 svn add
        checks = entries.map { $0.item != "conflicted" && $0.badge != .conflict && $0.item != "unversioned" }

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 740, height: 560),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "提交 — \(URL(fileURLWithPath: rootPath).lastPathComponent)"
        window.minSize = NSSize(width: 600, height: 420)
        super.init(window: window)

        let msgHeader = NSTextField(labelWithString: "提交说明")
        msgHeader.font = NSFont.boldSystemFont(ofSize: 12)
        let popup = NSPopUpButton()
        popup.addItem(withTitle: "最近提交说明…")
        history.forEach { popup.addItem(withTitle: $0.replacingOccurrences(of: "\n", with: " ")) }
        popup.target = self
        popup.action = #selector(useHistory(_:))
        let spacer1 = NSView()
        spacer1.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let msgBar = NSStackView(views: [msgHeader, spacer1, popup])
        msgBar.orientation = .horizontal

        message.font = NSFont.systemFont(ofSize: 13)
        message.delegate = self
        message.isRichText = false
        message.textContainerInset = NSSize(width: 6, height: 6)
        let messageScroll = NSScrollView()
        messageScroll.documentView = message
        messageScroll.hasVerticalScroller = true
        messageScroll.borderType = .bezelBorder
        messageScroll.heightAnchor.constraint(equalToConstant: 115).isActive = true

        let selAll = NSButton(title: "全选", target: self, action: #selector(selectAllItems))
        let selNone = NSButton(title: "全不选", target: self, action: #selector(deselectAllItems))
        let selVersioned = NSButton(title: "仅选已版本化", target: self, action: #selector(selectVersionedOnly))
        let tip = NSTextField(labelWithString: "双击行可对比差异 · 勾选未跟踪文件会自动先纳入版本控制")
        tip.font = NSFont.systemFont(ofSize: 11)
        tip.textColor = .secondaryLabelColor
        let spacer2 = NSView()
        spacer2.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let listBar = NSStackView(views: [selAll, selNone, selVersioned, spacer2, tip])
        listBar.orientation = .horizontal
        listBar.spacing = 6

        table.dataSource = self
        table.delegate = self
        table.usesAlternatingRowBackgroundColors = true
        table.rowHeight = 24
        table.doubleAction = #selector(openDiff)
        table.target = self
        let checkCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("check"))
        checkCol.title = ""
        checkCol.width = 28
        let itemCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("item"))
        itemCol.title = "状态"
        itemCol.width = 84
        let pathCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("path"))
        pathCol.title = "相对路径"
        pathCol.width = 560
        table.addTableColumn(checkCol)
        table.addTableColumn(itemCol)
        table.addTableColumn(pathCol)
        let tableScroll = NSScrollView()
        tableScroll.documentView = table
        tableScroll.hasVerticalScroller = true
        tableScroll.borderType = .bezelBorder

        hintLabel.font = NSFont.systemFont(ofSize: 11)
        hintLabel.textColor = .secondaryLabelColor

        button.target = self
        button.action = #selector(commit)
        button.bezelStyle = .rounded
        button.keyEquivalent = "\r"
        button.keyEquivalentModifierMask = [.command]
        let cancelBtn = NSButton(title: "取消", target: self, action: #selector(cancel))
        let spacer3 = NSView()
        spacer3.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let footer = NSStackView(views: [hintLabel, spacer3, cancelBtn, button])
        footer.orientation = .horizontal
        footer.spacing = 8

        let stack = NSStackView(views: [msgBar, messageScroll, listBar, tableScroll, footer])
        stack.orientation = .vertical
        stack.spacing = 8
        stack.edgeInsets = NSEdgeInsets(top: 12, left: 12, bottom: 12, right: 12)
        stack.translatesAutoresizingMaskIntoConstraints = false
        window.contentView = stack
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: window.contentView!.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: window.contentView!.trailingAnchor),
            stack.topAnchor.constraint(equalTo: window.contentView!.topAnchor),
            stack.bottomAnchor.constraint(equalTo: window.contentView!.bottomAnchor),
            msgBar.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -24),
            messageScroll.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -24),
            listBar.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -24),
            tableScroll.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -24),
            footer.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -24)
        ])

        refreshButton()
        window.center()
        window.initialFirstResponder = message
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func numberOfRows(in tableView: NSTableView) -> Int { entries.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let entry = entries[row]
        if tableColumn?.identifier.rawValue == "check" {
            let box = NSButton(checkboxWithTitle: "", target: self, action: #selector(toggle(_:)))
            box.tag = row
            box.state = checks[row] ? .on : .off
            box.isEnabled = entry.item != "conflicted"
            return box
        }
        if tableColumn?.identifier.rawValue == "item" {
            let field = NSTextField(labelWithString: entry.chineseLabel)
            field.textColor = StatusColor.color(for: entry.item)
            field.font = NSFont.systemFont(ofSize: 12, weight: .medium)
            return field
        }
        let prefix = rootPath + "/"
        let rel = entry.path.hasPrefix(prefix) ? String(entry.path.dropFirst(prefix.count)) : entry.path
        let field = NSTextField(labelWithString: rel)
        field.lineBreakMode = .byTruncatingMiddle
        field.font = NSFont.systemFont(ofSize: 12)
        return field
    }

    func textDidChange(_ notification: Notification) { refreshButton() }

    @objc private func toggle(_ sender: NSButton) {
        guard sender.tag >= 0, sender.tag < checks.count else { return }
        checks[sender.tag] = sender.state == .on
        refreshButton()
    }

    @objc private func selectAllItems() {
        for i in entries.indices where entries[i].item != "conflicted" { checks[i] = true }
        table.reloadData()
        refreshButton()
    }

    @objc private func deselectAllItems() {
        checks = Array(repeating: false, count: entries.count)
        table.reloadData()
        refreshButton()
    }

    @objc private func selectVersionedOnly() {
        for i in entries.indices {
            checks[i] = entries[i].item != "conflicted" && entries[i].item != "unversioned"
        }
        table.reloadData()
        refreshButton()
    }

    @objc private func openDiff() {
        let row = table.clickedRow
        guard row >= 0, row < entries.count else { return }
        onDiff?(entries[row])
    }

    @objc private func useHistory(_ sender: NSPopUpButton) {
        let index = sender.indexOfSelectedItem - 1
        guard index >= 0, index < history.count else { return }
        message.string = history[index]
        refreshButton()
    }

    @objc private func commit() {
        let text = message.string.trimmingCharacters(in: .whitespacesAndNewlines)
        let selected = entries.enumerated().compactMap { checks[$0.offset] ? $0.element : nil }
        guard !text.isEmpty, !selected.isEmpty else { return }
        let toAdd = selected.filter { $0.item == "unversioned" }.map(\.path)
        let allPaths = selected.map(\.path)
        onCommit(text, allPaths, toAdd)
        close()
    }

    @objc private func cancel() { close() }

    private func refreshButton() {
        let text = message.string.trimmingCharacters(in: .whitespacesAndNewlines)
        let count = checks.filter { $0 }.count
        button.isEnabled = !text.isEmpty && count > 0
        if text.isEmpty {
            hintLabel.stringValue = "请填写提交说明（⌘+回车提交）· 已选 \(count) 项"
        } else {
            hintLabel.stringValue = "已选 \(count) 项（⌘+回车提交）"
        }
    }
}

final class PathPickWindow: NSWindowController, NSTableViewDataSource, NSTableViewDelegate {
    private var checks: [Bool]
    private var paths: [String]
    private let onDone: ([String]?) -> Void
    private let table = NSTableView()

    init(paths: [String], onDone: @escaping ([String]?) -> Void) {
        self.paths = paths
        self.checks = Array(repeating: true, count: paths.count)
        self.onDone = onDone
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 580, height: 380),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "选择路径"
        super.init(window: window)

        table.dataSource = self
        table.delegate = self
        table.rowHeight = 24
        let checkCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("check"))
        checkCol.title = ""
        checkCol.width = 28
        let pathCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("path"))
        pathCol.title = "路径"
        pathCol.width = 500
        table.addTableColumn(checkCol)
        table.addTableColumn(pathCol)

        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder

        let add = NSButton(title: "添加路径…", target: self, action: #selector(addPath))
        let ok = NSButton(title: "继续", target: self, action: #selector(confirm))
        ok.keyEquivalent = "\r"
        let cancel = NSButton(title: "取消", target: self, action: #selector(cancel))
        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let bar = NSStackView(views: [add, spacer, cancel, ok])
        bar.orientation = .horizontal
        bar.spacing = 8

        let stack = NSStackView(views: [scroll, bar])
        stack.orientation = .vertical
        stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: 12, left: 12, bottom: 12, right: 12)
        stack.translatesAutoresizingMaskIntoConstraints = false
        window.contentView = stack
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: window.contentView!.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: window.contentView!.trailingAnchor),
            stack.topAnchor.constraint(equalTo: window.contentView!.topAnchor),
            stack.bottomAnchor.constraint(equalTo: window.contentView!.bottomAnchor),
            scroll.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -24),
            bar.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -24)
        ])
        window.center()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func numberOfRows(in tableView: NSTableView) -> Int { paths.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        if tableColumn?.identifier.rawValue == "check" {
            let box = NSButton(checkboxWithTitle: "", target: self, action: #selector(toggle(_:)))
            box.tag = row
            box.state = checks[row] ? .on : .off
            return box
        }
        let field = NSTextField(labelWithString: paths[row])
        field.lineBreakMode = .byTruncatingMiddle
        return field
    }

    @objc private func toggle(_ sender: NSButton) {
        guard sender.tag >= 0, sender.tag < checks.count else { return }
        checks[sender.tag] = sender.state == .on
    }

    @objc private func addPath() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        for url in panel.urls where !paths.contains(url.path) {
            paths.append(url.path)
            checks.append(true)
        }
        table.reloadData()
    }

    @objc private func confirm() {
        onDone(paths.enumerated().compactMap { checks[$0.offset] ? $0.element : nil })
        close()
    }

    @objc private func cancel() {
        onDone(nil)
        close()
    }
}

final class CheckoutWindow: NSWindowController, NSTextFieldDelegate {
    private let urlField = NSTextField()
    private let revisionField = NSTextField()
    private let depthPopup = NSPopUpButton()
    private let parentField = NSTextField()
    private let nameField = NSTextField()
    private var userEditedName = false
    private let onCheckout: (_ url: String, _ revision: String, _ depth: String, _ parent: String, _ name: String) -> Void

    private static let depths: [(String, String)] = [
        ("完全递归（默认）", "infinity"),
        ("仅直接子项（immediates）", "immediates"),
        ("仅文件（files）", "files"),
        ("仅此目录（empty）", "empty")
    ]

    init(
        initialURL: String = "",
        onCheckout: @escaping (_ url: String, _ revision: String, _ depth: String, _ parent: String, _ name: String) -> Void
    ) {
        self.onCheckout = onCheckout
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 560, height: 270),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "检出工作副本"
        super.init(window: window)

        urlField.stringValue = initialURL
        urlField.placeholderString = "https://svn.example.com/repo/trunk 或 file:///path/to/repo"
        urlField.delegate = self

        nameField.delegate = self
        if !initialURL.isEmpty {
            nameField.stringValue = Self.suggestName(from: initialURL)
        }

        revisionField.placeholderString = "留空默认为 HEAD，或填版本号 / {日期}"
        for (title, _) in Self.depths {
            depthPopup.addItem(withTitle: title)
        }
        parentField.stringValue = FileManager.default.homeDirectoryForCurrentUser.path

        let browse = NSButton(title: "选择…", target: self, action: #selector(browse))
        let parentRow = NSStackView(views: [parentField, browse])
        parentRow.orientation = .horizontal
        parentRow.spacing = 6

        let ok = NSButton(title: "检出", target: self, action: #selector(confirm))
        ok.keyEquivalent = "\r"
        let cancel = NSButton(title: "取消", target: self, action: #selector(cancelAction))
        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let footer = NSStackView(views: [spacer, cancel, ok])
        footer.orientation = .horizontal
        footer.spacing = 8

        let form = NSStackView(views: [
            labeled("版本库 URL", urlField),
            labeled("修订版本", revisionField),
            labeled("检出深度", depthPopup),
            labeled("保存位置", parentRow),
            labeled("目录名", nameField),
            footer
        ])
        form.orientation = .vertical
        form.spacing = 10
        form.edgeInsets = NSEdgeInsets(top: 14, left: 16, bottom: 14, right: 16)
        form.translatesAutoresizingMaskIntoConstraints = false
        window.contentView = form
        NSLayoutConstraint.activate([
            form.leadingAnchor.constraint(equalTo: window.contentView!.leadingAnchor),
            form.trailingAnchor.constraint(equalTo: window.contentView!.trailingAnchor),
            form.topAnchor.constraint(equalTo: window.contentView!.topAnchor),
            footer.widthAnchor.constraint(equalTo: form.widthAnchor, constant: -32)
        ])
        window.center()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func controlTextDidChange(_ obj: Notification) {
        if (obj.object as? NSTextField) === nameField {
            userEditedName = !nameField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        } else if (obj.object as? NSTextField) === urlField, !userEditedName {
            nameField.stringValue = Self.suggestName(from: urlField.stringValue)
        }
    }

    private static func suggestName(from raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let last = trimmed.split(separator: "/").last else { return "" }
        return String(last)
    }

    private func labeled(_ title: String, _ view: NSView) -> NSView {
        let label = NSTextField(labelWithString: title)
        label.alignment = .right
        label.widthAnchor.constraint(equalToConstant: 80).isActive = true
        let row = NSStackView(views: [label, view])
        row.orientation = .horizontal
        row.spacing = 8
        view.widthAnchor.constraint(greaterThanOrEqualToConstant: 360).isActive = true
        return row
    }

    @objc private func browse() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        if panel.runModal() == .OK, let url = panel.url {
            parentField.stringValue = url.path
        }
    }

    @objc private func confirm() {
        let url = urlField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = nameField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let parent = parentField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !url.isEmpty, !name.isEmpty, !parent.isEmpty else {
            Dialog.info("检出", "版本库 URL、保存位置和目录名都要填写。")
            return
        }
        let depthIdx = max(0, min(depthPopup.indexOfSelectedItem, Self.depths.count - 1))
        let depth = Self.depths[depthIdx].1
        onCheckout(url, revisionField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines), depth, parent, name)
        close()
    }

    @objc private func cancelAction() { close() }
}
