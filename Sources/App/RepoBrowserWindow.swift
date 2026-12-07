import AppKit

/// 远程版本库浏览器（支持浏览目录、切换版本、查看文件内容、检出、导出、新建目录、改名、删除与复制 URL）。
final class RepoBrowserWindow: NSWindowController, NSTableViewDataSource, NSTableViewDelegate {
    struct Handlers {
        var onList: (_ url: String, _ revision: String, _ done: @escaping ([RepoListEntry]) -> Void) -> Void
        var onCat: (_ url: String, _ revision: String) -> Void
        var onCheckout: (_ url: String) -> Void
        var onExport: (_ url: String, _ revision: String) -> Void
        var onMkdir: (_ parentURL: String, _ done: @escaping () -> Void) -> Void
        var onRename: (_ itemURL: String, _ done: @escaping () -> Void) -> Void
        var onDelete: (_ itemURL: String, _ done: @escaping () -> Void) -> Void
    }

    private var currentURL: String
    private var entries: [RepoListEntry] = []
    private let handlers: Handlers

    private let urlField = NSTextField()
    private let revField = NSTextField()
    private let table = NSTableView()
    private let statusLabel = NSTextField(labelWithString: "")
    private var selectionButtons: [NSButton] = []

    init(initialURL: String, handlers: Handlers) {
        self.currentURL = URLDisplay.decode(initialURL).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        self.handlers = handlers

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 880, height: 560),
            styleMask: [.titled, .closable, .resizable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = "版本库浏览器"
        window.minSize = NSSize(width: 680, height: 400)
        super.init(window: window)

        urlField.stringValue = currentURL
        urlField.placeholderString = "https://svn.example.com/repo"
        revField.placeholderString = "HEAD"
        revField.widthAnchor.constraint(equalToConstant: 80).isActive = true

        let upBtn = NSButton(title: "上级", target: self, action: #selector(goUp))
        let goBtn = NSButton(title: "转到", target: self, action: #selector(goAction))
        goBtn.keyEquivalent = "\r"
        let refreshBtn = NSButton(title: "刷新", target: self, action: #selector(reloadCurrent))
        let navBar = NSStackView(views: [upBtn, urlField, NSTextField(labelWithString: "版本:"), revField, goBtn, refreshBtn])
        navBar.orientation = .horizontal
        navBar.spacing = 6

        table.dataSource = self
        table.delegate = self
        table.usesAlternatingRowBackgroundColors = true
        table.rowHeight = 24
        table.doubleAction = #selector(doubleClicked)
        table.target = self

        let cols: [(String, String, CGFloat)] = [
            ("name", "名称", 340),
            ("rev", "修订", 72),
            ("author", "作者", 120),
            ("size", "大小", 90),
            ("date", "修改日期", 170)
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
        scroll.borderType = .bezelBorder

        let coBtn = NSButton(title: "检出…", target: self, action: #selector(checkoutAction))
        let exportBtn = NSButton(title: "导出…", target: self, action: #selector(exportAction))
        let mkdirBtn = NSButton(title: "新建目录…", target: self, action: #selector(mkdirAction))
        let renameBtn = NSButton(title: "改名…", target: self, action: #selector(renameAction))
        let deleteBtn = NSButton(title: "删除…", target: self, action: #selector(deleteAction))
        let copyURLBtn = NSButton(title: "复制 URL", target: self, action: #selector(copyURLAction))
        selectionButtons = [renameBtn, deleteBtn]
        selectionButtons.forEach { $0.isEnabled = false }

        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let actionBar = NSStackView(views: [coBtn, exportBtn, mkdirBtn, renameBtn, deleteBtn, spacer, copyURLBtn])
        actionBar.orientation = .horizontal
        actionBar.spacing = 8

        statusLabel.font = NSFont.systemFont(ofSize: 11)
        statusLabel.textColor = .secondaryLabelColor

        let root = NSStackView(views: [navBar, scroll, actionBar, statusLabel])
        root.orientation = .vertical
        root.alignment = .leading
        root.spacing = 8
        root.edgeInsets = NSEdgeInsets(top: 12, left: 12, bottom: 10, right: 12)
        root.translatesAutoresizingMaskIntoConstraints = false
        window.contentView = root
        NSLayoutConstraint.activate([
            root.leadingAnchor.constraint(equalTo: window.contentView!.leadingAnchor),
            root.trailingAnchor.constraint(equalTo: window.contentView!.trailingAnchor),
            root.topAnchor.constraint(equalTo: window.contentView!.topAnchor),
            root.bottomAnchor.constraint(equalTo: window.contentView!.bottomAnchor),
            navBar.widthAnchor.constraint(equalTo: root.widthAnchor, constant: -24),
            scroll.widthAnchor.constraint(equalTo: root.widthAnchor, constant: -24),
            actionBar.widthAnchor.constraint(equalTo: root.widthAnchor, constant: -24)
        ])

        window.center()
        if !currentURL.isEmpty {
            load(url: currentURL)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func numberOfRows(in tableView: NSTableView) -> Int { entries.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let entry = entries[row]
        let id = tableColumn?.identifier.rawValue ?? ""
        let text: String
        switch id {
        case "name":
            text = (entry.isDirectory ? "📁 " : "📄 ") + entry.name
        case "rev":
            text = entry.revision.isEmpty ? "—" : "r\(entry.revision)"
        case "author":
            text = entry.author
        case "size":
            if let size = entry.size {
                text = ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
            } else {
                text = "—"
            }
        default:
            text = entry.date.count >= 19 ? String(entry.date.prefix(19)).replacingOccurrences(of: "T", with: " ") : entry.date
        }
        let field = NSTextField(labelWithString: text)
        field.lineBreakMode = .byTruncatingTail
        field.font = id == "name" ? NSFont.systemFont(ofSize: 12, weight: entry.isDirectory ? .medium : .regular) : NSFont.systemFont(ofSize: 12)
        if id != "name" { field.textColor = .secondaryLabelColor }
        return field
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        let hasSel = table.selectedRow >= 0 && table.selectedRow < entries.count
        selectionButtons.forEach { $0.isEnabled = hasSel }
    }

    private func selectedItemURL() -> String {
        let row = table.selectedRow
        if row >= 0, row < entries.count {
            return "\(currentURL)/\(entries[row].name)"
        }
        return currentURL
    }

    private func load(url: String) {
        let clean = URLDisplay.decode(url).trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !clean.isEmpty else { return }
        currentURL = clean
        urlField.stringValue = clean
        statusLabel.stringValue = "正在加载 \(clean)…"
        let rev = revField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        handlers.onList(clean, rev) { [weak self] list in
            self?.entries = list
            self?.table.reloadData()
            self?.selectionButtons.forEach { $0.isEnabled = false }
            self?.statusLabel.stringValue = "共 \(list.count) 项"
        }
    }

    @objc private func goAction() { load(url: urlField.stringValue) }
    @objc private func reloadCurrent() { load(url: currentURL) }

    @objc private func goUp() {
        let encoded = URLDisplay.encodeForSvn(currentURL)
        guard let url = URL(string: encoded) else { return }
        let parent = URLDisplay.decode(url.deletingLastPathComponent().absoluteString).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard parent.contains("://"), parent != currentURL else { return }
        load(url: parent)
    }

    @objc private func doubleClicked() {
        let row = table.clickedRow
        guard row >= 0, row < entries.count else { return }
        let entry = entries[row]
        let childURL = "\(currentURL)/\(entry.name)"
        if entry.isDirectory {
            load(url: childURL)
        } else {
            let rev = revField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            handlers.onCat(childURL, rev)
        }
    }

    @objc private func checkoutAction() { handlers.onCheckout(selectedItemURL()) }

    @objc private func exportAction() {
        let rev = revField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        handlers.onExport(selectedItemURL(), rev)
    }

    @objc private func mkdirAction() {
        handlers.onMkdir(currentURL) { [weak self] in self?.reloadCurrent() }
    }

    @objc private func renameAction() {
        guard table.selectedRow >= 0 else { return }
        handlers.onRename(selectedItemURL()) { [weak self] in self?.reloadCurrent() }
    }

    @objc private func deleteAction() {
        guard table.selectedRow >= 0 else { return }
        handlers.onDelete(selectedItemURL()) { [weak self] in self?.reloadCurrent() }
    }

    @objc private func copyURLAction() {
        let readable = URLDisplay.decode(selectedItemURL())
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(readable, forType: .string)
        statusLabel.stringValue = "已复制 URL：\(readable)"
    }
}
