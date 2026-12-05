import AppKit

/// Subversion 属性编辑器窗口（支持增/改/删属性、递归应用与常用内置属性预设）。
final class PropertiesWindow: NSWindowController, NSTableViewDataSource, NSTableViewDelegate {
    struct Handlers {
        var onSet: (_ name: String, _ value: String, _ recursive: Bool, _ done: @escaping ([SvnPropertyEntry]) -> Void) -> Void
        var onDelete: (_ name: String, _ recursive: Bool, _ done: @escaping ([SvnPropertyEntry]) -> Void) -> Void
        var onRefresh: (_ done: @escaping ([SvnPropertyEntry]) -> Void) -> Void
    }

    private var entries: [SvnPropertyEntry]
    private let handlers: Handlers
    private let table = NSTableView()
    private let nameField = NSComboBox()
    private let valueView = NSTextView()
    private let recursiveBox = NSButton(checkboxWithTitle: "递归应用到子目录", target: nil, action: nil)
    private let deleteBtn = NSButton(title: "删除选中属性", target: nil, action: nil)

    private static let presets = [
        "svn:ignore",
        "svn:global-ignores",
        "svn:eol-style",
        "svn:executable",
        "svn:needs-lock",
        "svn:keywords",
        "svn:externals",
        "svn:mime-type"
    ]

    init(targetPath: String, entries: [SvnPropertyEntry], handlers: Handlers) {
        self.entries = entries
        self.handlers = handlers

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 720, height: 500),
            styleMask: [.titled, .closable, .resizable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = "属性 — \(URL(fileURLWithPath: targetPath).lastPathComponent)"
        super.init(window: window)

        table.dataSource = self
        table.delegate = self
        table.usesAlternatingRowBackgroundColors = true
        table.rowHeight = 24
        let nameCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("name"))
        nameCol.title = "属性名"
        nameCol.width = 200
        let valCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("value"))
        valCol.title = "属性值"
        valCol.width = 460
        table.addTableColumn(nameCol)
        table.addTableColumn(valCol)

        let tableScroll = NSScrollView()
        tableScroll.documentView = table
        tableScroll.hasVerticalScroller = true
        tableScroll.borderType = .bezelBorder
        tableScroll.heightAnchor.constraint(greaterThanOrEqualToConstant: 180).isActive = true

        nameField.addItems(withObjectValues: Self.presets)
        nameField.placeholderString = "选择或输入属性名，如 svn:ignore"
        nameField.completes = true

        valueView.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        valueView.isRichText = false
        valueView.textContainerInset = NSSize(width: 6, height: 6)
        let valScroll = NSScrollView()
        valScroll.documentView = valueView
        valScroll.hasVerticalScroller = true
        valScroll.borderType = .bezelBorder
        valScroll.heightAnchor.constraint(equalToConstant: 120).isActive = true

        let saveBtn = NSButton(title: "保存属性", target: self, action: #selector(saveProp))
        saveBtn.bezelStyle = .rounded
        deleteBtn.target = self
        deleteBtn.action = #selector(deleteProp)
        deleteBtn.isEnabled = false
        let refreshBtn = NSButton(title: "刷新", target: self, action: #selector(refreshAction))

        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let btnBar = NSStackView(views: [recursiveBox, spacer, refreshBtn, deleteBtn, saveBtn])
        btnBar.orientation = .horizontal
        btnBar.spacing = 8

        let nameRow = NSStackView(views: [NSTextField(labelWithString: "属性名："), nameField])
        nameRow.orientation = .horizontal
        nameRow.spacing = 8

        let root = NSStackView(views: [tableScroll, nameRow, valScroll, btnBar])
        root.orientation = .vertical
        root.alignment = .leading
        root.spacing = 10
        root.edgeInsets = NSEdgeInsets(top: 12, left: 12, bottom: 12, right: 12)
        root.translatesAutoresizingMaskIntoConstraints = false
        window.contentView = root
        NSLayoutConstraint.activate([
            root.leadingAnchor.constraint(equalTo: window.contentView!.leadingAnchor),
            root.trailingAnchor.constraint(equalTo: window.contentView!.trailingAnchor),
            root.topAnchor.constraint(equalTo: window.contentView!.topAnchor),
            root.bottomAnchor.constraint(equalTo: window.contentView!.bottomAnchor),
            tableScroll.widthAnchor.constraint(equalTo: root.widthAnchor, constant: -24),
            nameRow.widthAnchor.constraint(equalTo: root.widthAnchor, constant: -24),
            valScroll.widthAnchor.constraint(equalTo: root.widthAnchor, constant: -24),
            btnBar.widthAnchor.constraint(equalTo: root.widthAnchor, constant: -24)
        ])
        window.center()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func numberOfRows(in tableView: NSTableView) -> Int { entries.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let entry = entries[row]
        let text = tableColumn?.identifier.rawValue == "name"
            ? entry.name
            : entry.value.replacingOccurrences(of: "\n", with: " ↵ ")
        let field = NSTextField(labelWithString: text)
        field.lineBreakMode = .byTruncatingTail
        field.font = NSFont.monospacedSystemFont(ofSize: 12, weight: tableColumn?.identifier.rawValue == "name" ? .medium : .regular)
        return field
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        let row = table.selectedRow
        deleteBtn.isEnabled = row >= 0 && row < entries.count
        guard row >= 0, row < entries.count else { return }
        nameField.stringValue = entries[row].name
        valueView.string = entries[row].value
    }

    @objc private func saveProp() {
        let name = nameField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { Dialog.info("属性", "请填写属性名。"); return }
        let val = valueView.string
        handlers.onSet(name, val, recursiveBox.state == .on) { [weak self] updated in
            self?.entries = updated
            self?.table.reloadData()
        }
    }

    @objc private func deleteProp() {
        let row = table.selectedRow
        guard row >= 0, row < entries.count else { return }
        let name = entries[row].name
        handlers.onDelete(name, recursiveBox.state == .on) { [weak self] updated in
            self?.entries = updated
            self?.table.reloadData()
            self?.nameField.stringValue = ""
            self?.valueView.string = ""
            self?.deleteBtn.isEnabled = false
        }
    }

    @objc private func refreshAction() {
        handlers.onRefresh { [weak self] updated in
            self?.entries = updated
            self?.table.reloadData()
        }
    }
}

/// 创建分支 / 标签对话框。
final class BranchTagWindow: NSWindowController {
    private let sourceLabel = NSTextField(labelWithString: "")
    private let targetField = NSTextField()
    private let messageField = NSTextField()
    private let switchBox = NSButton(checkboxWithTitle: "创建后立即切换当前工作副本到新分支", target: nil, action: nil)
    private let onConfirm: (_ targetURL: String, _ message: String, _ switchAfter: Bool) -> Void

    init(
        sourceURL: String,
        repoRoot: String,
        onConfirm: @escaping (_ targetURL: String, _ message: String, _ switchAfter: Bool) -> Void
    ) {
        self.onConfirm = onConfirm
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 580, height: 240),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "创建分支 / 标签"
        super.init(window: window)

        sourceLabel.stringValue = sourceURL
        sourceLabel.lineBreakMode = .byTruncatingMiddle
        sourceLabel.textColor = .secondaryLabelColor

        let base = repoRoot.isEmpty ? sourceURL : repoRoot
        targetField.stringValue = "\(base)/branches/new-branch"
        messageField.stringValue = "Create branch"

        let ok = NSButton(title: "创建", target: self, action: #selector(confirm))
        ok.keyEquivalent = "\r"
        let cancel = NSButton(title: "取消", target: self, action: #selector(cancelAction))
        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let footer = NSStackView(views: [spacer, cancel, ok])
        footer.orientation = .horizontal
        footer.spacing = 8

        let stack = NSStackView(views: [
            labeled("源 URL", sourceLabel),
            labeled("目标 URL", targetField),
            labeled("提交说明", messageField),
            switchBox,
            footer
        ])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: 14, left: 16, bottom: 14, right: 16)
        stack.translatesAutoresizingMaskIntoConstraints = false
        window.contentView = stack
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: window.contentView!.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: window.contentView!.trailingAnchor),
            stack.topAnchor.constraint(equalTo: window.contentView!.topAnchor),
            footer.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -32)
        ])
        window.center()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    private func labeled(_ title: String, _ view: NSView) -> NSView {
        let label = NSTextField(labelWithString: title)
        label.alignment = .right
        label.widthAnchor.constraint(equalToConstant: 72).isActive = true
        let row = NSStackView(views: [label, view])
        row.orientation = .horizontal
        row.spacing = 8
        view.widthAnchor.constraint(greaterThanOrEqualToConstant: 440).isActive = true
        return row
    }

    @objc private func confirm() {
        let target = targetField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let msg = messageField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !target.isEmpty, !msg.isEmpty else {
            Dialog.info("创建分支 / 标签", "目标 URL 和提交说明不能为空。")
            return
        }
        onConfirm(target, msg, switchBox.state == .on)
        close()
    }

    @objc private func cancelAction() { close() }
}

/// 切换分支/URL 对话框。
final class SwitchWindow: NSWindowController {
    private let targetField = NSTextField()
    private let revField = NSTextField()
    private let onConfirm: (_ targetURL: String, _ revision: String) -> Void

    init(currentURL: String, onConfirm: @escaping (_ targetURL: String, _ revision: String) -> Void) {
        self.onConfirm = onConfirm
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 580, height: 210),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "切换工作副本"
        super.init(window: window)

        let cur = NSTextField(labelWithString: currentURL)
        cur.lineBreakMode = .byTruncatingMiddle
        cur.textColor = .secondaryLabelColor
        targetField.stringValue = currentURL
        revField.placeholderString = "留空默认为 HEAD"

        let ok = NSButton(title: "切换", target: self, action: #selector(confirm))
        ok.keyEquivalent = "\r"
        let cancel = NSButton(title: "取消", target: self, action: #selector(cancelAction))
        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let footer = NSStackView(views: [spacer, cancel, ok])
        footer.orientation = .horizontal
        footer.spacing = 8

        let stack = NSStackView(views: [
            labeled("当前 URL", cur),
            labeled("目标 URL", targetField),
            labeled("修订版本", revField),
            footer
        ])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: 14, left: 16, bottom: 14, right: 16)
        stack.translatesAutoresizingMaskIntoConstraints = false
        window.contentView = stack
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: window.contentView!.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: window.contentView!.trailingAnchor),
            stack.topAnchor.constraint(equalTo: window.contentView!.topAnchor),
            footer.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -32)
        ])
        window.center()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    private func labeled(_ title: String, _ view: NSView) -> NSView {
        let label = NSTextField(labelWithString: title)
        label.alignment = .right
        label.widthAnchor.constraint(equalToConstant: 72).isActive = true
        let row = NSStackView(views: [label, view])
        row.orientation = .horizontal
        row.spacing = 8
        view.widthAnchor.constraint(greaterThanOrEqualToConstant: 440).isActive = true
        return row
    }

    @objc private func confirm() {
        let target = targetField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !target.isEmpty else { return }
        onConfirm(target, revField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines))
        close()
    }

    @objc private func cancelAction() { close() }
}

/// 合并对话框（支持预演合并 Dry-run 与正式合并）。
final class MergeWindow: NSWindowController {
    private let sourceField = NSTextField()
    private let rangeField = NSTextField()
    private let onMerge: (_ sourceURL: String, _ range: String, _ dryRun: Bool) -> Void

    init(defaultURL: String, onMerge: @escaping (_ sourceURL: String, _ range: String, _ dryRun: Bool) -> Void) {
        self.onMerge = onMerge
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 580, height: 205),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "合并"
        super.init(window: window)

        sourceField.stringValue = defaultURL
        sourceField.placeholderString = "要合并进来的源分支 URL"
        rangeField.placeholderString = "可选，如 123 或 120-125；留空合并全部未合并修订"

        let dryRunBtn = NSButton(title: "预演合并 (Dry-run)", target: self, action: #selector(runDry))
        let mergeBtn = NSButton(title: "执行合并", target: self, action: #selector(runMerge))
        mergeBtn.keyEquivalent = "\r"
        let cancelBtn = NSButton(title: "取消", target: self, action: #selector(cancelAction))
        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let footer = NSStackView(views: [dryRunBtn, spacer, cancelBtn, mergeBtn])
        footer.orientation = .horizontal
        footer.spacing = 8

        let stack = NSStackView(views: [
            labeled("源分支 URL", sourceField),
            labeled("修订范围", rangeField),
            footer
        ])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.edgeInsets = NSEdgeInsets(top: 16, left: 16, bottom: 16, right: 16)
        stack.translatesAutoresizingMaskIntoConstraints = false
        window.contentView = stack
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: window.contentView!.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: window.contentView!.trailingAnchor),
            stack.topAnchor.constraint(equalTo: window.contentView!.topAnchor),
            footer.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -32)
        ])
        window.center()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    private func labeled(_ title: String, _ view: NSView) -> NSView {
        let label = NSTextField(labelWithString: title)
        label.alignment = .right
        label.widthAnchor.constraint(equalToConstant: 80).isActive = true
        let row = NSStackView(views: [label, view])
        row.orientation = .horizontal
        row.spacing = 8
        view.widthAnchor.constraint(greaterThanOrEqualToConstant: 430).isActive = true
        return row
    }

    @objc private func runDry() {
        let url = sourceField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !url.isEmpty else { return }
        onMerge(url, rangeField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines), true)
    }

    @objc private func runMerge() {
        let url = sourceField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !url.isEmpty else { return }
        onMerge(url, rangeField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines), false)
        close()
    }

    @objc private func cancelAction() { close() }
}

/// 重定位版本库根 URL 对话框。
final class RelocateWindow: NSWindowController {
    private let newField = NSTextField()
    private let onConfirm: (_ newRootURL: String) -> Void

    init(oldRootURL: String, onConfirm: @escaping (_ newRootURL: String) -> Void) {
        self.onConfirm = onConfirm
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 580, height: 195),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "重定位版本库"
        super.init(window: window)

        let oldLabel = NSTextField(labelWithString: oldRootURL)
        oldLabel.lineBreakMode = .byTruncatingMiddle
        oldLabel.textColor = .secondaryLabelColor
        newField.stringValue = oldRootURL

        let warn = NSTextField(wrappingLabelWithString: "仅当同一版本库的服务器域名、协议或根路径发生迁移时使用重定位。切换分支请使用「切换…」。")
        warn.font = NSFont.systemFont(ofSize: 11)
        warn.textColor = .secondaryLabelColor

        let ok = NSButton(title: "重定位", target: self, action: #selector(confirm))
        ok.keyEquivalent = "\r"
        let cancel = NSButton(title: "取消", target: self, action: #selector(cancelAction))
        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let footer = NSStackView(views: [spacer, cancel, ok])
        footer.orientation = .horizontal
        footer.spacing = 8

        let stack = NSStackView(views: [
            labeled("旧根 URL", oldLabel),
            labeled("新根 URL", newField),
            warn,
            footer
        ])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: 14, left: 16, bottom: 14, right: 16)
        stack.translatesAutoresizingMaskIntoConstraints = false
        window.contentView = stack
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: window.contentView!.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: window.contentView!.trailingAnchor),
            stack.topAnchor.constraint(equalTo: window.contentView!.topAnchor),
            warn.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -32),
            footer.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -32)
        ])
        window.center()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    private func labeled(_ title: String, _ view: NSView) -> NSView {
        let label = NSTextField(labelWithString: title)
        label.alignment = .right
        label.widthAnchor.constraint(equalToConstant: 72).isActive = true
        let row = NSStackView(views: [label, view])
        row.orientation = .horizontal
        row.spacing = 8
        view.widthAnchor.constraint(greaterThanOrEqualToConstant: 440).isActive = true
        return row
    }

    @objc private func confirm() {
        let target = newField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !target.isEmpty else { return }
        onConfirm(target)
        close()
    }

    @objc private func cancelAction() { close() }
}

/// 搁置项管理窗口（SVN 1.10+ x-shelve / x-unshelve / x-shelf-drop / x-shelf-diff）。
final class ShelvesWindow: NSWindowController, NSTableViewDataSource, NSTableViewDelegate {
    struct Handlers {
        var onDiff: (String) -> Void
        var onUnshelve: (String, @escaping ([ShelfItem]) -> Void) -> Void
        var onDrop: (String, @escaping ([ShelfItem]) -> Void) -> Void
        var onRefresh: (@escaping ([ShelfItem]) -> Void) -> Void
    }

    private var items: [ShelfItem]
    private let handlers: Handlers
    private let table = NSTableView()
    private var opButtons: [NSButton] = []

    init(rootPath: String, items: [ShelfItem], handlers: Handlers) {
        self.items = items
        self.handlers = handlers

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 380),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "搁置项管理 — \(URL(fileURLWithPath: rootPath).lastPathComponent)"
        super.init(window: window)

        table.dataSource = self
        table.delegate = self
        table.usesAlternatingRowBackgroundColors = true
        table.rowHeight = 24
        table.doubleAction = #selector(diffAction)
        table.target = self
        let nameCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("name"))
        nameCol.title = "搁置名称"
        nameCol.width = 180
        let descCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("summary"))
        descCol.title = "详情"
        descCol.width = 410
        table.addTableColumn(nameCol)
        table.addTableColumn(descCol)

        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder

        let diffBtn = NSButton(title: "查看差异", target: self, action: #selector(diffAction))
        let unshelveBtn = NSButton(title: "恢复到工作副本", target: self, action: #selector(unshelveAction))
        let dropBtn = NSButton(title: "丢弃搁置", target: self, action: #selector(dropAction))
        let refreshBtn = NSButton(title: "刷新", target: self, action: #selector(refreshAction))
        opButtons = [diffBtn, unshelveBtn, dropBtn]
        opButtons.forEach { $0.isEnabled = false }

        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let bar = NSStackView(views: [diffBtn, unshelveBtn, dropBtn, spacer, refreshBtn])
        bar.orientation = .horizontal
        bar.spacing = 8

        let root = NSStackView(views: [scroll, bar])
        root.orientation = .vertical
        root.spacing = 10
        root.edgeInsets = NSEdgeInsets(top: 12, left: 12, bottom: 12, right: 12)
        root.translatesAutoresizingMaskIntoConstraints = false
        window.contentView = root
        NSLayoutConstraint.activate([
            root.leadingAnchor.constraint(equalTo: window.contentView!.leadingAnchor),
            root.trailingAnchor.constraint(equalTo: window.contentView!.trailingAnchor),
            root.topAnchor.constraint(equalTo: window.contentView!.topAnchor),
            root.bottomAnchor.constraint(equalTo: window.contentView!.bottomAnchor),
            scroll.widthAnchor.constraint(equalTo: root.widthAnchor, constant: -24),
            bar.widthAnchor.constraint(equalTo: root.widthAnchor, constant: -24)
        ])
        window.center()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func numberOfRows(in tableView: NSTableView) -> Int { items.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let item = items[row]
        let text = tableColumn?.identifier.rawValue == "name" ? item.name : item.summary
        let field = NSTextField(labelWithString: text)
        field.lineBreakMode = .byTruncatingTail
        return field
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        let enabled = table.selectedRow >= 0 && table.selectedRow < items.count
        opButtons.forEach { $0.isEnabled = enabled }
    }

    private func selectedName() -> String? {
        let row = table.selectedRow >= 0 ? table.selectedRow : table.clickedRow
        guard row >= 0, row < items.count else { return nil }
        return items[row].name
    }

    @objc private func diffAction() {
        guard let name = selectedName() else { return }
        handlers.onDiff(name)
    }

    @objc private func unshelveAction() {
        guard let name = selectedName() else { return }
        handlers.onUnshelve(name) { [weak self] updated in
            self?.items = updated
            self?.table.reloadData()
        }
    }

    @objc private func dropAction() {
        guard let name = selectedName() else { return }
        guard Dialog.confirm("丢弃搁置项", "确定永久删除搁置项「\(name)」？此操作不可撤销。", ok: "删除") else { return }
        handlers.onDrop(name) { [weak self] updated in
            self?.items = updated
            self?.table.reloadData()
        }
    }

    @objc private func refreshAction() {
        handlers.onRefresh { [weak self] updated in
            self?.items = updated
            self?.table.reloadData()
        }
    }
}

/// 逐行追溯（Blame / Annotate）窗口。
final class BlameWindow: NSWindowController, NSTableViewDataSource, NSTableViewDelegate {
    private let lines: [BlameLine]
    private let table = NSTableView()

    init(filePath: String, lines: [BlameLine]) {
        self.lines = lines
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 960, height: 580),
            styleMask: [.titled, .closable, .resizable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = "追溯 — \(URL(fileURLWithPath: filePath).lastPathComponent)"
        super.init(window: window)

        table.dataSource = self
        table.delegate = self
        table.usesAlternatingRowBackgroundColors = true
        table.rowHeight = 20
        table.gridStyleMask = [.solidVerticalGridLineMask]

        let cols: [(String, String, CGFloat)] = [
            ("line", "行", 48),
            ("rev", "版本", 66),
            ("author", "作者", 100),
            ("date", "日期", 100),
            ("code", "代码内容", 610)
        ]
        for (id, heading, width) in cols {
            let col = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(id))
            col.title = heading
            col.width = width
            table.addTableColumn(col)
        }

        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.translatesAutoresizingMaskIntoConstraints = false
        window.contentView = scroll
        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo: window.contentView!.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: window.contentView!.trailingAnchor),
            scroll.topAnchor.constraint(equalTo: window.contentView!.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: window.contentView!.bottomAnchor)
        ])
        window.center()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func numberOfRows(in tableView: NSTableView) -> Int { lines.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let item = lines[row]
        let id = tableColumn?.identifier.rawValue ?? ""
        let text: String
        var color: NSColor = .labelColor
        switch id {
        case "line":
            text = "\(item.lineNumber)"
            color = .secondaryLabelColor
        case "rev":
            text = item.revision.isEmpty ? "—" : "r\(item.revision)"
            color = .systemBlue
        case "author":
            text = item.author
            color = .secondaryLabelColor
        case "date":
            text = String(item.date.prefix(10))
            color = .secondaryLabelColor
        default:
            text = item.content
        }
        let field = NSTextField(labelWithString: text)
        field.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        field.textColor = color
        field.lineBreakMode = .byTruncatingTail
        if id == "line" { field.alignment = .right }
        return field
    }
}

/// 创建本地版本库对话框（对应文档「创建本地版本库」）。
final class CreateRepoWindow: NSWindowController {
    private let pathField = NSTextField()
    private let layoutBox = NSButton(checkboxWithTitle: "创建标准目录布局（/trunk、/branches、/tags）", target: nil, action: nil)
    private let msgField = NSTextField()
    private let onCreate: (_ path: String, _ createLayout: Bool, _ layoutMessage: String) -> Void

    init(initialPath: String = "", onCreate: @escaping (_ path: String, _ createLayout: Bool, _ layoutMessage: String) -> Void) {
        self.onCreate = onCreate
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 560, height: 215),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "创建本地版本库"
        super.init(window: window)

        pathField.stringValue = initialPath.isEmpty
            ? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("svn-repo").path
            : initialPath
        layoutBox.state = .on
        msgField.stringValue = "Initial repository layout"

        let browse = NSButton(title: "选择…", target: self, action: #selector(browse))
        let pathRow = NSStackView(views: [pathField, browse])
        pathRow.orientation = .horizontal
        pathRow.spacing = 6

        let ok = NSButton(title: "创建", target: self, action: #selector(confirm))
        ok.keyEquivalent = "\r"
        let cancel = NSButton(title: "取消", target: self, action: #selector(cancelAction))
        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let footer = NSStackView(views: [spacer, cancel, ok])
        footer.orientation = .horizontal
        footer.spacing = 8

        let stack = NSStackView(views: [
            labeled("目标文件夹", pathRow),
            layoutBox,
            labeled("布局说明", msgField),
            footer
        ])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: 14, left: 16, bottom: 14, right: 16)
        stack.translatesAutoresizingMaskIntoConstraints = false
        window.contentView = stack
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: window.contentView!.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: window.contentView!.trailingAnchor),
            stack.topAnchor.constraint(equalTo: window.contentView!.topAnchor),
            footer.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -32)
        ])
        window.center()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    private func labeled(_ title: String, _ view: NSView) -> NSView {
        let label = NSTextField(labelWithString: title)
        label.alignment = .right
        label.widthAnchor.constraint(equalToConstant: 78).isActive = true
        let row = NSStackView(views: [label, view])
        row.orientation = .horizontal
        row.spacing = 8
        view.widthAnchor.constraint(greaterThanOrEqualToConstant: 420).isActive = true
        return row
    }

    @objc private func browse() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        if panel.runModal() == .OK, let url = panel.url {
            pathField.stringValue = url.path
        }
    }

    @objc private func confirm() {
        let path = pathField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !path.isEmpty else { return }
        let msg = msgField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        onCreate(path, layoutBox.state == .on, msg.isEmpty ? "Initial layout" : msg)
        close()
    }

    @objc private func cancelAction() { close() }
}
