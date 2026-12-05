import AppKit

final class TextWindow: NSWindowController {
    private let textView = NSTextView()
    private var contentText = ""

    convenience init(title: String, text: String) {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 720, height: 480),
            styleMask: [.titled, .closable, .resizable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = title
        self.init(window: window)
        self.contentText = text

        let copyBtn = NSButton(title: "复制全部", target: self, action: #selector(copyAll))
        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let bar = NSStackView(views: [spacer, copyBtn])
        bar.orientation = .horizontal

        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        textView.isEditable = false
        textView.isSelectable = true
        textView.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        textView.textContainerInset = NSSize(width: 8, height: 8)
        textView.string = text
        scroll.documentView = textView

        let root = NSStackView(views: [bar, scroll])
        root.orientation = .vertical
        root.spacing = 8
        root.edgeInsets = NSEdgeInsets(top: 10, left: 12, bottom: 12, right: 12)
        root.translatesAutoresizingMaskIntoConstraints = false
        window.contentView = root
        NSLayoutConstraint.activate([
            root.leadingAnchor.constraint(equalTo: window.contentView!.leadingAnchor),
            root.trailingAnchor.constraint(equalTo: window.contentView!.trailingAnchor),
            root.topAnchor.constraint(equalTo: window.contentView!.topAnchor),
            root.bottomAnchor.constraint(equalTo: window.contentView!.bottomAnchor),
            bar.widthAnchor.constraint(equalTo: root.widthAnchor, constant: -24),
            scroll.widthAnchor.constraint(equalTo: root.widthAnchor, constant: -24)
        ])
        window.center()
    }

    @objc private func copyAll() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(contentText, forType: .string)
    }
}

/// 语法高亮的 Unified Diff 查看器，支持一键复制与保存为 .patch。
final class UnifiedDiffWindow: NSWindowController {
    private let diffText: String
    private let defaultPatchName: String

    init(title: String, diffText: String, defaultPatchName: String = "changes.patch") {
        self.diffText = diffText
        self.defaultPatchName = defaultPatchName
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 880, height: 560),
            styleMask: [.titled, .closable, .resizable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = title
        super.init(window: window)

        let (added, deleted) = Self.countStats(diffText)
        let statLabel = NSTextField(labelWithString: "+\(added) 行 · -\(deleted) 行")
        statLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        statLabel.textColor = .secondaryLabelColor

        let copyBtn = NSButton(title: "复制差异", target: self, action: #selector(copyDiff))
        let saveBtn = NSButton(title: "保存为 .patch…", target: self, action: #selector(savePatch))
        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let bar = NSStackView(views: [statLabel, spacer, copyBtn, saveBtn])
        bar.orientation = .horizontal
        bar.spacing = 8

        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.borderType = .bezelBorder

        let textView = NSTextView()
        textView.isEditable = false
        textView.isSelectable = true
        textView.textContainerInset = NSSize(width: 8, height: 8)
        textView.textStorage?.setAttributedString(Self.highlight(diffText))
        scroll.documentView = textView

        let root = NSStackView(views: [bar, scroll])
        root.orientation = .vertical
        root.spacing = 8
        root.edgeInsets = NSEdgeInsets(top: 10, left: 12, bottom: 12, right: 12)
        root.translatesAutoresizingMaskIntoConstraints = false
        window.contentView = root
        NSLayoutConstraint.activate([
            root.leadingAnchor.constraint(equalTo: window.contentView!.leadingAnchor),
            root.trailingAnchor.constraint(equalTo: window.contentView!.trailingAnchor),
            root.topAnchor.constraint(equalTo: window.contentView!.topAnchor),
            root.bottomAnchor.constraint(equalTo: window.contentView!.bottomAnchor),
            bar.widthAnchor.constraint(equalTo: root.widthAnchor, constant: -24),
            scroll.widthAnchor.constraint(equalTo: root.widthAnchor, constant: -24)
        ])
        window.center()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    private static func countStats(_ text: String) -> (Int, Int) {
        var added = 0, deleted = 0
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            if line.hasPrefix("+") && !line.hasPrefix("+++") { added += 1 }
            else if line.hasPrefix("-") && !line.hasPrefix("---") { deleted += 1 }
        }
        return (added, deleted)
    }

    private static func highlight(_ text: String) -> NSAttributedString {
        let font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        let boldFont = NSFont.monospacedSystemFont(ofSize: 12, weight: .bold)
        let result = NSMutableAttributedString()
        let lines = text.components(separatedBy: "\n")
        for (idx, line) in lines.enumerated() {
            let chunk = idx < lines.count - 1 ? line + "\n" : line
            var attrs: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: NSColor.labelColor
            ]
            if line.hasPrefix("Index: ") || line.hasPrefix("====") || line.hasPrefix("---") || line.hasPrefix("+++") {
                attrs[.font] = boldFont
                attrs[.backgroundColor] = NSColor.controlBackgroundColor
            } else if line.hasPrefix("@@") {
                attrs[.foregroundColor] = NSColor.systemBlue
                attrs[.backgroundColor] = NSColor.systemBlue.withAlphaComponent(0.10)
            } else if line.hasPrefix("+") {
                attrs[.backgroundColor] = NSColor.systemGreen.withAlphaComponent(0.16)
            } else if line.hasPrefix("-") {
                attrs[.backgroundColor] = NSColor.systemRed.withAlphaComponent(0.16)
            }
            result.append(NSAttributedString(string: chunk, attributes: attrs))
        }
        return result
    }

    @objc private func copyDiff() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(diffText, forType: .string)
    }

    @objc private func savePatch() {
        Dialog.savePatch(defaultName: defaultPatchName, content: diffText)
    }
}

/// 同步滚动、带行号与行级高亮的并排比较窗口。
final class DiffWindow: NSWindowController, NSTableViewDataSource, NSTableViewDelegate {
    private let diffResult: DiffResult
    private var visibleRows: [DiffRow] = []
    private let table = NSTableView()
    private let onlyChangesBox = NSButton(checkboxWithTitle: "仅显示改动行", target: nil, action: nil)
    private let onExportPatch: (() -> Void)?

    init(
        title: String,
        leftTitle: String,
        left: String,
        rightTitle: String,
        right: String,
        onExportPatch: (() -> Void)? = nil
    ) {
        self.diffResult = DiffEngine.compute(left: left, right: right)
        self.visibleRows = diffResult.rows
        self.onExportPatch = onExportPatch

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1020, height: 620),
            styleMask: [.titled, .closable, .resizable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = title
        window.minSize = NSSize(width: 720, height: 380)
        super.init(window: window)

        let statsText: String
        if diffResult.hasChanges {
            statsText = "+\(diffResult.addedCount) 新增 · -\(diffResult.deletedCount) 删除 · ~\(diffResult.modifiedCount) 修改"
        } else {
            statsText = "文件内容完全一致"
        }
        let statsLabel = NSTextField(labelWithString: statsText)
        statsLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        statsLabel.textColor = diffResult.hasChanges ? .labelColor : .systemGreen

        onlyChangesBox.target = self
        onlyChangesBox.action = #selector(toggleFilter)

        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        var barViews: [NSView] = [statsLabel, spacer, onlyChangesBox]
        if onExportPatch != nil {
            barViews.append(NSButton(title: "保存为 .patch…", target: self, action: #selector(exportPatch)))
        }
        let bar = NSStackView(views: barViews)
        bar.orientation = .horizontal
        bar.spacing = 10

        table.dataSource = self
        table.delegate = self
        table.rowHeight = 20
        table.intercellSpacing = NSSize(width: 4, height: 0)
        table.gridStyleMask = [.solidVerticalGridLineMask]

        let cols: [(String, String, CGFloat)] = [
            ("lnum", "#", 46),
            ("ltext", leftTitle, 440),
            ("rnum", "#", 46),
            ("rtext", rightTitle, 440)
        ]
        for (id, heading, width) in cols {
            let col = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(id))
            col.title = heading
            col.width = width
            col.resizingMask = id.hasSuffix("text") ? .userResizingMask : []
            table.addTableColumn(col)
        }

        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.borderType = .bezelBorder

        let root = NSStackView(views: [bar, scroll])
        root.orientation = .vertical
        root.spacing = 8
        root.edgeInsets = NSEdgeInsets(top: 10, left: 12, bottom: 12, right: 12)
        root.translatesAutoresizingMaskIntoConstraints = false
        window.contentView = root
        NSLayoutConstraint.activate([
            root.leadingAnchor.constraint(equalTo: window.contentView!.leadingAnchor),
            root.trailingAnchor.constraint(equalTo: window.contentView!.trailingAnchor),
            root.topAnchor.constraint(equalTo: window.contentView!.topAnchor),
            root.bottomAnchor.constraint(equalTo: window.contentView!.bottomAnchor),
            bar.widthAnchor.constraint(equalTo: root.widthAnchor, constant: -24),
            scroll.widthAnchor.constraint(equalTo: root.widthAnchor, constant: -24)
        ])
        window.center()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func numberOfRows(in tableView: NSTableView) -> Int { visibleRows.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard visibleRows.indices.contains(row) else { return nil }
        let item = visibleRows[row]
        let id = tableColumn?.identifier.rawValue ?? ""

        let text: String
        var bgColor: NSColor?
        var textColor: NSColor = .labelColor

        switch id {
        case "lnum":
            text = item.leftNumber.map(String.init) ?? ""
            textColor = .secondaryLabelColor
        case "rnum":
            text = item.rightNumber.map(String.init) ?? ""
            textColor = .secondaryLabelColor
        case "ltext":
            text = item.leftText
            if item.kind == .deleted { bgColor = NSColor.systemRed.withAlphaComponent(0.18) }
            else if item.kind == .modified { bgColor = NSColor.systemOrange.withAlphaComponent(0.18) }
        default:
            text = item.rightText
            if item.kind == .added { bgColor = NSColor.systemGreen.withAlphaComponent(0.18) }
            else if item.kind == .modified { bgColor = NSColor.systemOrange.withAlphaComponent(0.18) }
        }

        let field = NSTextField(labelWithString: text)
        field.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        field.textColor = textColor
        field.lineBreakMode = .byTruncatingTail
        if id.hasSuffix("num") { field.alignment = .right }
        if let bgColor {
            field.drawsBackground = true
            field.backgroundColor = bgColor
        }
        return field
    }

    @objc private func toggleFilter() {
        if onlyChangesBox.state == .on {
            visibleRows = diffResult.rows.filter { $0.kind != .equal }
        } else {
            visibleRows = diffResult.rows
        }
        table.reloadData()
    }

    @objc private func exportPatch() {
        onExportPatch?()
    }
}

/// 增强版日志窗口：支持实时搜索、分栏查看提交详情与改动路径列表、加载更多、查看差异与更新到此版本。
final class LogWindow: NSWindowController, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate {
    private var allEntries: [LogEntry]
    private var filteredEntries: [LogEntry]
    private let onDiff: (LogEntry) -> Void
    private let onUpdateToRev: ((String) -> Void)?
    private let onLoadMore: ((String, @escaping ([LogEntry]) -> Void) -> Void)?

    private let searchField = NSSearchField()
    private let countLabel = NSTextField(labelWithString: "")
    private let loadMoreBtn = NSButton(title: "加载更多", target: nil, action: nil)
    private let diffBtn = NSButton(title: "查看此次差异", target: nil, action: nil)
    private let updateToBtn = NSButton(title: "更新到此版本", target: nil, action: nil)

    private let table = NSTableView()
    private let messageView = NSTextView()
    private let pathsTable = NSTableView()
    private var selectedPaths: [String] = []

    init(
        title: String = "日志",
        entries: [LogEntry],
        onDiff: @escaping (LogEntry) -> Void,
        onUpdateToRev: ((String) -> Void)? = nil,
        onLoadMore: ((String, @escaping ([LogEntry]) -> Void) -> Void)? = nil
    ) {
        self.allEntries = entries
        self.filteredEntries = entries
        self.onDiff = onDiff
        self.onUpdateToRev = onUpdateToRev
        self.onLoadMore = onLoadMore

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 880, height: 600),
            styleMask: [.titled, .closable, .resizable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = title
        window.minSize = NSSize(width: 680, height: 420)
        super.init(window: window)

        searchField.placeholderString = "按版本号、作者、提交说明或路径过滤…"
        searchField.delegate = self
        searchField.widthAnchor.constraint(greaterThanOrEqualToConstant: 260).isActive = true

        countLabel.font = NSFont.systemFont(ofSize: 11)
        countLabel.textColor = .secondaryLabelColor

        loadMoreBtn.target = self
        loadMoreBtn.action = #selector(loadMore)
        loadMoreBtn.isHidden = onLoadMore == nil

        diffBtn.target = self
        diffBtn.action = #selector(openSelectedDiff)
        diffBtn.isEnabled = false

        updateToBtn.target = self
        updateToBtn.action = #selector(updateToSelected)
        updateToBtn.isEnabled = false
        updateToBtn.isHidden = onUpdateToRev == nil

        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let topBar = NSStackView(views: [searchField, countLabel, spacer, diffBtn, updateToBtn, loadMoreBtn])
        topBar.orientation = .horizontal
        topBar.spacing = 8

        table.dataSource = self
        table.delegate = self
        table.usesAlternatingRowBackgroundColors = true
        table.rowHeight = 24
        table.doubleAction = #selector(openSelectedDiff)
        table.target = self
        for (id, heading, width) in [("rev", "版本", 72), ("author", "作者", 110), ("date", "日期", 155), ("msg", "提交说明", 480)] {
            let col = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(id))
            col.title = heading
            col.width = CGFloat(width)
            table.addTableColumn(col)
        }
        let tableScroll = NSScrollView()
        tableScroll.documentView = table
        tableScroll.hasVerticalScroller = true
        tableScroll.borderType = .bezelBorder

        messageView.isEditable = false
        messageView.isSelectable = true
        messageView.font = NSFont.systemFont(ofSize: 12)
        messageView.textContainerInset = NSSize(width: 6, height: 6)
        let msgScroll = NSScrollView()
        msgScroll.documentView = messageView
        msgScroll.hasVerticalScroller = true
        msgScroll.borderType = .bezelBorder
        msgScroll.heightAnchor.constraint(greaterThanOrEqualToConstant: 70).isActive = true

        pathsTable.dataSource = self
        pathsTable.delegate = self
        pathsTable.rowHeight = 22
        pathsTable.doubleAction = #selector(openSelectedDiff)
        pathsTable.target = self
        let actCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("p_act"))
        actCol.title = "动作"
        actCol.width = 48
        let pathCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("p_path"))
        pathCol.title = "变更路径"
        pathCol.width = 760
        pathsTable.addTableColumn(actCol)
        pathsTable.addTableColumn(pathCol)
        let pathsScroll = NSScrollView()
        pathsScroll.documentView = pathsTable
        pathsScroll.hasVerticalScroller = true
        pathsScroll.borderType = .bezelBorder

        let detailSplit = NSSplitView()
        detailSplit.isVertical = false
        detailSplit.dividerStyle = .thin
        detailSplit.addArrangedSubview(msgScroll)
        detailSplit.addArrangedSubview(pathsScroll)

        let mainSplit = NSSplitView()
        mainSplit.isVertical = false
        mainSplit.dividerStyle = .thin
        mainSplit.addArrangedSubview(tableScroll)
        mainSplit.addArrangedSubview(detailSplit)

        let root = NSStackView(views: [topBar, mainSplit])
        root.orientation = .vertical
        root.spacing = 8
        root.edgeInsets = NSEdgeInsets(top: 12, left: 12, bottom: 12, right: 12)
        root.translatesAutoresizingMaskIntoConstraints = false
        window.contentView = root
        NSLayoutConstraint.activate([
            root.leadingAnchor.constraint(equalTo: window.contentView!.leadingAnchor),
            root.trailingAnchor.constraint(equalTo: window.contentView!.trailingAnchor),
            root.topAnchor.constraint(equalTo: window.contentView!.topAnchor),
            root.bottomAnchor.constraint(equalTo: window.contentView!.bottomAnchor),
            topBar.widthAnchor.constraint(equalTo: root.widthAnchor, constant: -24),
            mainSplit.widthAnchor.constraint(equalTo: root.widthAnchor, constant: -24),
            tableScroll.heightAnchor.constraint(greaterThanOrEqualToConstant: 240)
        ])

        updateCountLabel()
        if !filteredEntries.isEmpty {
            table.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
            updateDetailPane()
        }
        window.center()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func numberOfRows(in tableView: NSTableView) -> Int {
        tableView === table ? filteredEntries.count : selectedPaths.count
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        if tableView === table {
            let entry = filteredEntries[row]
            let id = tableColumn?.identifier.rawValue ?? ""
            let value: String
            switch id {
            case "rev": value = "r\(entry.revision)"
            case "author": value = entry.author
            case "date": value = Self.formatDate(entry.date)
            default: value = entry.message.replacingOccurrences(of: "\n", with: " ")
            }
            let field = NSTextField(labelWithString: value)
            field.lineBreakMode = .byTruncatingTail
            field.font = id == "rev" ? NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium) : NSFont.systemFont(ofSize: 12)
            return field
        } else {
            let raw = selectedPaths[row]
            let parts = raw.split(separator: " ", maxSplits: 1).map(String.init)
            let act = parts.first ?? ""
            let path = parts.count > 1 ? parts[1] : raw
            let isAct = tableColumn?.identifier.rawValue == "p_act"
            let field = NSTextField(labelWithString: isAct ? act : path)
            field.font = NSFont.monospacedSystemFont(ofSize: 12, weight: isAct ? .bold : .regular)
            field.textColor = isAct ? StatusColor.color(for: act) : .labelColor
            field.lineBreakMode = .byTruncatingMiddle
            return field
        }
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        if (notification.object as? NSTableView) === table {
            updateDetailPane()
        }
    }

    func controlTextDidChange(_ obj: Notification) {
        applyFilter()
    }

    private func applyFilter() {
        let q = searchField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if q.isEmpty {
            filteredEntries = allEntries
        } else {
            filteredEntries = allEntries.filter { entry in
                entry.revision.lowercased().contains(q)
                    || entry.author.lowercased().contains(q)
                    || entry.message.lowercased().contains(q)
                    || entry.paths.contains { $0.lowercased().contains(q) }
            }
        }
        table.reloadData()
        updateCountLabel()
        updateDetailPane()
    }

    private func updateCountLabel() {
        countLabel.stringValue = "共 \(filteredEntries.count) 条"
    }

    private func updateDetailPane() {
        let row = table.selectedRow
        guard row >= 0, row < filteredEntries.count else {
            messageView.string = ""
            selectedPaths = []
            pathsTable.reloadData()
            diffBtn.isEnabled = false
            updateToBtn.isEnabled = false
            return
        }
        let entry = filteredEntries[row]
        messageView.string = "r\(entry.revision)  ·  \(entry.author)  ·  \(Self.formatDate(entry.date))\n\n\(entry.message)"
        selectedPaths = entry.paths
        pathsTable.reloadData()
        diffBtn.isEnabled = true
        updateToBtn.isEnabled = true
    }

    private static func formatDate(_ iso: String) -> String {
        if iso.count >= 19 {
            return String(iso.prefix(19)).replacingOccurrences(of: "T", with: " ")
        }
        return iso
    }

    @objc private func openSelectedDiff() {
        let row = table.selectedRow >= 0 ? table.selectedRow : table.clickedRow
        guard row >= 0, row < filteredEntries.count else { return }
        onDiff(filteredEntries[row])
    }

    @objc private func updateToSelected() {
        let row = table.selectedRow
        guard row >= 0, row < filteredEntries.count else { return }
        onUpdateToRev?(filteredEntries[row].revision)
    }

    @objc private func loadMore() {
        guard let lastRev = allEntries.last?.revision, let revNum = Int(lastRev), revNum > 1 else {
            loadMoreBtn.isEnabled = false
            return
        }
        loadMoreBtn.isEnabled = false
        onLoadMore?("\(revNum - 1)") { [weak self] more in
            guard let self else { return }
            self.loadMoreBtn.isEnabled = !more.isEmpty
            let existing = Set(self.allEntries.map(\.revision))
            let fresh = more.filter { !existing.contains($0.revision) }
            self.allEntries.append(contentsOf: fresh)
            self.applyFilter()
        }
    }
}

/// 可直接操作的「检视修改 / 工作副本状态浏览器」。
final class ChangesWindow: NSWindowController, NSTableViewDataSource, NSTableViewDelegate {
    struct Handlers {
        var onDiff: (StatusEntry) -> Void
        var onCommit: ([String]) -> Void
        var onAdd: ([String]) -> Void
        var onRevert: ([String]) -> Void
        var onResolve: ([String]) -> Void
        var onShelve: ([String]) -> Void
        var onCreatePatch: ([String]) -> Void
        var onRefresh: (@escaping ([StatusEntry]) -> Void) -> Void
    }

    private let rootPath: String
    private var allEntries: [StatusEntry]
    private var visibleEntries: [StatusEntry] = []
    private let handlers: Handlers

    private let filterSegment = NSSegmentedControl(labels: ["全部", "已修改", "未跟踪", "有冲突"], trackingMode: .selectOne, target: nil, action: nil)
    private let countLabel = NSTextField(labelWithString: "")
    private let table = NSTableView()
    private var selectionButtons: [NSButton] = []

    init(rootPath: String, entries: [StatusEntry], handlers: Handlers) {
        self.rootPath = PathID.normalize(rootPath)
        self.allEntries = entries
        self.handlers = handlers

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 840, height: 500),
            styleMask: [.titled, .closable, .resizable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = "检视修改 — \(URL(fileURLWithPath: rootPath).lastPathComponent)"
        window.minSize = NSSize(width: 680, height: 360)
        super.init(window: window)

        filterSegment.selectedSegment = 0
        filterSegment.target = self
        filterSegment.action = #selector(filterChanged)

        countLabel.font = NSFont.systemFont(ofSize: 12)
        countLabel.textColor = .secondaryLabelColor

        let refreshBtn = NSButton(title: "刷新", target: self, action: #selector(refreshAction))
        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let topBar = NSStackView(views: [filterSegment, countLabel, spacer, refreshBtn])
        topBar.orientation = .horizontal
        topBar.spacing = 10

        table.dataSource = self
        table.delegate = self
        table.usesAlternatingRowBackgroundColors = true
        table.allowsMultipleSelection = true
        table.rowHeight = 24
        table.doubleAction = #selector(diffAction)
        table.target = self

        let statusCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("item"))
        statusCol.title = "状态"
        statusCol.width = 90
        let pathCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("path"))
        pathCol.title = "相对路径"
        pathCol.width = 680
        table.addTableColumn(statusCol)
        table.addTableColumn(pathCol)

        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder

        let ops: [(String, Selector)] = [
            ("比较", #selector(diffAction)),
            ("提交…", #selector(commitAction)),
            ("增加", #selector(addAction)),
            ("恢复…", #selector(revertAction)),
            ("解决冲突…", #selector(resolveAction)),
            ("搁置…", #selector(shelveAction)),
            ("创建补丁…", #selector(patchAction)),
            ("在访达中显示", #selector(revealAction))
        ]
        let buttons = ops.map { title, action -> NSButton in
            let btn = NSButton(title: title, target: self, action: action)
            selectionButtons.append(btn)
            return btn
        }
        let bottomBar = NSStackView(views: buttons)
        bottomBar.orientation = .horizontal
        bottomBar.spacing = 6

        let root = NSStackView(views: [topBar, scroll, bottomBar])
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
            topBar.widthAnchor.constraint(equalTo: root.widthAnchor, constant: -24),
            scroll.widthAnchor.constraint(equalTo: root.widthAnchor, constant: -24)
        ])

        applyFilter()
        window.center()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func numberOfRows(in tableView: NSTableView) -> Int { visibleEntries.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let entry = visibleEntries[row]
        if tableColumn?.identifier.rawValue == "item" {
            let field = NSTextField(labelWithString: entry.chineseLabel)
            field.textColor = StatusColor.color(for: entry.item)
            field.font = NSFont.systemFont(ofSize: 12, weight: .medium)
            return field
        }
        let rel = Self.relative(entry.path, to: rootPath)
        let field = NSTextField(labelWithString: rel)
        field.lineBreakMode = .byTruncatingMiddle
        field.font = NSFont.systemFont(ofSize: 12)
        return field
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        updateButtons()
    }

    private func applyFilter() {
        switch filterSegment.selectedSegment {
        case 1:
            visibleEntries = allEntries.filter { ["modified", "added", "deleted", "replaced", "missing"].contains($0.item) }
        case 2:
            visibleEntries = allEntries.filter { $0.item == "unversioned" }
        case 3:
            visibleEntries = allEntries.filter { $0.item == "conflicted" || $0.badge == .conflict }
        default:
            visibleEntries = allEntries
        }
        countLabel.stringValue = visibleEntries.isEmpty ? "工作副本干净，没有改动" : "共 \(visibleEntries.count) 项"
        table.reloadData()
        updateButtons()
    }

    private func selectedEntries() -> [StatusEntry] {
        var rows = table.selectedRowIndexes
        if rows.isEmpty, table.clickedRow >= 0 {
            rows = IndexSet(integer: table.clickedRow)
        }
        return rows.compactMap { visibleEntries.indices.contains($0) ? visibleEntries[$0] : nil }
    }

    private func updateButtons() {
        let hasSel = !table.selectedRowIndexes.isEmpty
        selectionButtons.forEach { $0.isEnabled = hasSel }
    }

    private static func relative(_ path: String, to root: String) -> String {
        if path == root { return "." }
        let prefix = root + "/"
        return path.hasPrefix(prefix) ? String(path.dropFirst(prefix.count)) : path
    }

    @objc private func filterChanged() { applyFilter() }
    @objc private func diffAction() {
        guard let first = selectedEntries().first else { return }
        handlers.onDiff(first)
    }
    @objc private func commitAction() {
        let paths = selectedEntries().map(\.path)
        guard !paths.isEmpty else { return }
        handlers.onCommit(paths)
    }
    @objc private func addAction() {
        let paths = selectedEntries().filter { $0.item == "unversioned" }.map(\.path)
        guard !paths.isEmpty else { Dialog.info("增加", "请先选择未跟踪的文件。"); return }
        handlers.onAdd(paths)
    }
    @objc private func revertAction() {
        let paths = selectedEntries().map(\.path)
        guard !paths.isEmpty else { return }
        handlers.onRevert(paths)
    }
    @objc private func resolveAction() {
        let paths = selectedEntries().map(\.path)
        guard !paths.isEmpty else { return }
        handlers.onResolve(paths)
    }
    @objc private func shelveAction() {
        let paths = selectedEntries().map(\.path)
        guard !paths.isEmpty else { return }
        handlers.onShelve(paths)
    }
    @objc private func patchAction() {
        let paths = selectedEntries().map(\.path)
        guard !paths.isEmpty else { return }
        handlers.onCreatePatch(paths)
    }
    @objc private func revealAction() {
        let urls = selectedEntries().map { URL(fileURLWithPath: $0.path) }
        guard !urls.isEmpty else { return }
        NSWorkspace.shared.activateFileViewerSelecting(urls)
    }
    @objc private func refreshAction() {
        handlers.onRefresh { [weak self] updated in
            self?.allEntries = updated
            self?.applyFilter()
        }
    }
}

/// 更新结果：把 svn update 的原始输出整理成「改了什么」的清单。
final class UpdateWindow: NSWindowController, NSTableViewDataSource, NSTableViewDelegate {
    private let entries: [UpdateEntry]
    private let table = NSTableView()

    init(summary: UpdateSummary) {
        self.entries = summary.entries
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 780, height: 460),
            styleMask: [.titled, .closable, .resizable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        var title = "更新结果"
        if let revision = summary.revision { title += " · r\(revision)" }
        window.title = title
        super.init(window: window)

        table.dataSource = self
        table.delegate = self
        table.usesAlternatingRowBackgroundColors = true
        table.rowHeight = 24
        table.doubleAction = #selector(revealEntry)
        table.target = self
        for (id, heading, width) in [("action", "动作", 90), ("path", "路径", 640)] {
            let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(id))
            column.title = heading
            column.width = CGFloat(width)
            table.addTableColumn(column)
        }
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder

        var parts: [String] = []
        if let revision = summary.revision {
            parts.append(summary.upToDate ? "已是最新版本 r\(revision)" : "已更新到 r\(revision)")
        }
        if summary.hasChanges {
            let counts = Dictionary(grouping: summary.entries, by: \.label)
                .map { "\($0.key) \($0.value.count)" }
                .sorted()
            parts.append("共 \(summary.entries.count) 项：" + counts.joined(separator: "、"))
        } else {
            parts.append("没有文件被修改")
        }
        let header = NSTextField(wrappingLabelWithString: parts.joined(separator: "；"))
        header.font = NSFont.systemFont(ofSize: 13, weight: .medium)

        let root = NSStackView(views: [header] + summary.notes.map { NSTextField(wrappingLabelWithString: $0) } + [scroll])
        root.orientation = .vertical
        root.alignment = .leading
        root.spacing = 8
        root.edgeInsets = NSEdgeInsets(top: 12, left: 12, bottom: 12, right: 12)
        root.translatesAutoresizingMaskIntoConstraints = false
        window.contentView = root
        NSLayoutConstraint.activate([
            root.leadingAnchor.constraint(equalTo: window.contentView!.leadingAnchor),
            root.trailingAnchor.constraint(equalTo: window.contentView!.trailingAnchor),
            root.topAnchor.constraint(equalTo: window.contentView!.topAnchor),
            root.bottomAnchor.constraint(equalTo: window.contentView!.bottomAnchor),
            scroll.widthAnchor.constraint(equalTo: root.widthAnchor, constant: -24)
        ])
        window.center()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func numberOfRows(in tableView: NSTableView) -> Int { entries.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let entry = entries[row]
        if tableColumn?.identifier.rawValue == "action" {
            let field = NSTextField(labelWithString: entry.label)
            field.textColor = StatusColor.color(for: entry.action)
            field.font = NSFont.systemFont(ofSize: 12, weight: .medium)
            return field
        }
        let field = NSTextField(labelWithString: entry.path)
        field.lineBreakMode = .byTruncatingMiddle
        return field
    }

    @objc private func revealEntry() {
        let row = table.clickedRow
        guard row >= 0, row < entries.count else { return }
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: entries[row].path)])
    }
}
