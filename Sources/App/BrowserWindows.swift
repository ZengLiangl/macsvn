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

/// 统一的更新进度与结果窗口：点击「更新」立即弹出，实时流式显示变更条目，结束时明确展示更新清单、已是最新、已停止或失败详情。
final class UpdateWindow: NSWindowController, NSTableViewDataSource, NSTableViewDelegate {
    private let targetTitle: String
    private let displayBasePath: String
    private var streamParser: UpdateStreamParser
    private var command: String
    private var onStop: (() -> Void)?
    private var entries: [UpdateEntry] = []
    private var isFinished = false
    private var isRawVisible = false

    private let spinner = NSProgressIndicator()
    private let statusIconView = NSImageView()
    private let statusTitleLabel = NSTextField(labelWithString: "")
    private let subtitleLabel = NSTextField(labelWithString: "")
    private let table = NSTableView()
    private let tableScroll = NSScrollView()
    private let emptyBox = NSBox()
    private let emptySpinner = NSProgressIndicator()
    private let emptyIconView = NSImageView()
    private let emptyTitleLabel = NSTextField(labelWithString: "")
    private let emptyDetailLabel = NSTextField(wrappingLabelWithString: "")
    private let rawScroll = NSTextView.scrollableTextView()
    private let rawTextView: NSTextView
    private let notesLabel = NSTextField(wrappingLabelWithString: "")
    private let copyCmdButton = NSButton(title: "复制命令", target: nil, action: nil)
    private let toggleRawButton = NSButton(title: "查看原始输出", target: nil, action: nil)
    private let stopButton = NSButton(title: "停止", target: nil, action: nil)
    private let okButton = NSButton(title: "确定", target: nil, action: nil)

    init(
        targetTitle: String,
        targetSubtitle: String,
        displayBasePath: String,
        cwd: URL,
        command: String,
        onStop: @escaping () -> Void
    ) {
        self.targetTitle = targetTitle
        self.displayBasePath = PathID.normalize(displayBasePath)
        self.streamParser = UpdateStreamParser(cwd: cwd)
        self.command = command
        self.onStop = onStop
        self.rawTextView = rawScroll.documentView as! NSTextView

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 760, height: 460),
            styleMask: [.titled, .closable, .resizable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.minSize = NSSize(width: 580, height: 360)
        window.title = "更新 — \(targetTitle)（正在更新…）"
        super.init(window: window)

        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isDisplayedWhenStopped = false
        spinner.translatesAutoresizingMaskIntoConstraints = false

        statusIconView.imageScaling = .scaleProportionallyUpOrDown
        statusIconView.translatesAutoresizingMaskIntoConstraints = false
        statusIconView.isHidden = true

        let indicatorSlot = NSView()
        indicatorSlot.translatesAutoresizingMaskIntoConstraints = false
        indicatorSlot.addSubview(spinner)
        indicatorSlot.addSubview(statusIconView)
        NSLayoutConstraint.activate([
            indicatorSlot.widthAnchor.constraint(equalToConstant: 20),
            indicatorSlot.heightAnchor.constraint(equalToConstant: 20),
            spinner.centerXAnchor.constraint(equalTo: indicatorSlot.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: indicatorSlot.centerYAnchor),
            statusIconView.centerXAnchor.constraint(equalTo: indicatorSlot.centerXAnchor),
            statusIconView.centerYAnchor.constraint(equalTo: indicatorSlot.centerYAnchor),
            statusIconView.widthAnchor.constraint(equalToConstant: 18),
            statusIconView.heightAnchor.constraint(equalToConstant: 18)
        ])

        statusTitleLabel.font = NSFont.systemFont(ofSize: 13, weight: .semibold)
        statusTitleLabel.lineBreakMode = .byTruncatingTail
        subtitleLabel.font = NSFont.systemFont(ofSize: 11)
        subtitleLabel.textColor = .secondaryLabelColor
        subtitleLabel.lineBreakMode = .byTruncatingMiddle
        subtitleLabel.stringValue = targetSubtitle
        subtitleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let titleStack = NSStackView(views: [statusTitleLabel, subtitleLabel])
        titleStack.orientation = .vertical
        titleStack.alignment = .leading
        titleStack.spacing = 2
        titleStack.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let headerRow = NSStackView(views: [indicatorSlot, titleStack])
        headerRow.orientation = .horizontal
        headerRow.alignment = .centerY
        headerRow.spacing = 10
        headerRow.setContentHuggingPriority(.required, for: .vertical)

        // 空状态卡片（独立于 tableScroll 之外，避免被 NSScrollView.tile() 压到表头上）
        emptyBox.boxType = .custom
        emptyBox.cornerRadius = 6
        emptyBox.borderWidth = 1
        emptyBox.borderColor = .separatorColor
        emptyBox.fillColor = .controlBackgroundColor
        emptyBox.contentViewMargins = .zero
        emptyBox.translatesAutoresizingMaskIntoConstraints = false

        emptySpinner.style = .spinning
        emptySpinner.controlSize = .regular
        emptySpinner.isDisplayedWhenStopped = false
        emptySpinner.translatesAutoresizingMaskIntoConstraints = false

        emptyIconView.imageScaling = .scaleProportionallyUpOrDown
        emptyIconView.translatesAutoresizingMaskIntoConstraints = false
        emptyIconView.isHidden = true

        let emptyIndicatorSlot = NSView()
        emptyIndicatorSlot.translatesAutoresizingMaskIntoConstraints = false
        emptyIndicatorSlot.addSubview(emptySpinner)
        emptyIndicatorSlot.addSubview(emptyIconView)
        NSLayoutConstraint.activate([
            emptyIndicatorSlot.widthAnchor.constraint(equalToConstant: 32),
            emptyIndicatorSlot.heightAnchor.constraint(equalToConstant: 32),
            emptySpinner.centerXAnchor.constraint(equalTo: emptyIndicatorSlot.centerXAnchor),
            emptySpinner.centerYAnchor.constraint(equalTo: emptyIndicatorSlot.centerYAnchor),
            emptyIconView.centerXAnchor.constraint(equalTo: emptyIndicatorSlot.centerXAnchor),
            emptyIconView.centerYAnchor.constraint(equalTo: emptyIndicatorSlot.centerYAnchor),
            emptyIconView.widthAnchor.constraint(equalToConstant: 28),
            emptyIconView.heightAnchor.constraint(equalToConstant: 28)
        ])

        emptyTitleLabel.font = NSFont.systemFont(ofSize: 14, weight: .medium)
        emptyTitleLabel.textColor = .labelColor
        emptyTitleLabel.alignment = .center

        emptyDetailLabel.font = NSFont.systemFont(ofSize: 12)
        emptyDetailLabel.textColor = .secondaryLabelColor
        emptyDetailLabel.alignment = .center

        let emptyStack = NSStackView(views: [emptyIndicatorSlot, emptyTitleLabel, emptyDetailLabel])
        emptyStack.orientation = .vertical
        emptyStack.alignment = .centerX
        emptyStack.spacing = 8
        emptyStack.translatesAutoresizingMaskIntoConstraints = false

        let emptyContainer = NSView()
        emptyContainer.addSubview(emptyStack)
        emptyBox.contentView = emptyContainer
        NSLayoutConstraint.activate([
            emptyStack.centerXAnchor.constraint(equalTo: emptyContainer.centerXAnchor),
            emptyStack.centerYAnchor.constraint(equalTo: emptyContainer.centerYAnchor),
            emptyStack.leadingAnchor.constraint(greaterThanOrEqualTo: emptyContainer.leadingAnchor, constant: 24),
            emptyStack.trailingAnchor.constraint(lessThanOrEqualTo: emptyContainer.trailingAnchor, constant: -24),
            emptyStack.topAnchor.constraint(greaterThanOrEqualTo: emptyContainer.topAnchor, constant: 16),
            emptyStack.bottomAnchor.constraint(lessThanOrEqualTo: emptyContainer.bottomAnchor, constant: -16)
        ])

        table.dataSource = self
        table.delegate = self
        table.usesAlternatingRowBackgroundColors = true
        table.rowHeight = 24
        table.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        table.doubleAction = #selector(revealEntry)
        table.target = self

        let actionCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("action"))
        actionCol.title = "动作"
        actionCol.width = 90
        actionCol.minWidth = 68
        actionCol.resizingMask = .userResizingMask
        let pathCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("path"))
        pathCol.title = "路径"
        pathCol.width = 620
        pathCol.minWidth = 240
        pathCol.resizingMask = .autoresizingMask
        table.addTableColumn(actionCol)
        table.addTableColumn(pathCol)

        tableScroll.documentView = table
        tableScroll.hasVerticalScroller = true
        tableScroll.borderType = .bezelBorder
        tableScroll.translatesAutoresizingMaskIntoConstraints = false
        tableScroll.isHidden = true

        rawTextView.isEditable = false
        rawTextView.isSelectable = true
        rawTextView.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        rawTextView.textContainerInset = NSSize(width: 8, height: 8)
        rawTextView.isHorizontallyResizable = false
        rawTextView.textContainer?.widthTracksTextView = true
        rawScroll.hasVerticalScroller = true
        rawScroll.hasHorizontalScroller = false
        rawScroll.borderType = .bezelBorder
        rawScroll.translatesAutoresizingMaskIntoConstraints = false
        rawScroll.isHidden = true

        let contentBox = NSView()
        contentBox.translatesAutoresizingMaskIntoConstraints = false
        contentBox.setContentHuggingPriority(.defaultLow, for: .vertical)
        contentBox.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        contentBox.addSubview(emptyBox)
        contentBox.addSubview(tableScroll)
        contentBox.addSubview(rawScroll)
        NSLayoutConstraint.activate([
            emptyBox.leadingAnchor.constraint(equalTo: contentBox.leadingAnchor),
            emptyBox.trailingAnchor.constraint(equalTo: contentBox.trailingAnchor),
            emptyBox.topAnchor.constraint(equalTo: contentBox.topAnchor),
            emptyBox.bottomAnchor.constraint(equalTo: contentBox.bottomAnchor),
            tableScroll.leadingAnchor.constraint(equalTo: contentBox.leadingAnchor),
            tableScroll.trailingAnchor.constraint(equalTo: contentBox.trailingAnchor),
            tableScroll.topAnchor.constraint(equalTo: contentBox.topAnchor),
            tableScroll.bottomAnchor.constraint(equalTo: contentBox.bottomAnchor),
            rawScroll.leadingAnchor.constraint(equalTo: contentBox.leadingAnchor),
            rawScroll.trailingAnchor.constraint(equalTo: contentBox.trailingAnchor),
            rawScroll.topAnchor.constraint(equalTo: contentBox.topAnchor),
            rawScroll.bottomAnchor.constraint(equalTo: contentBox.bottomAnchor),
            contentBox.heightAnchor.constraint(greaterThanOrEqualToConstant: 200)
        ])

        notesLabel.font = NSFont.systemFont(ofSize: 11.5)
        notesLabel.textColor = .secondaryLabelColor
        notesLabel.setContentHuggingPriority(.required, for: .vertical)
        notesLabel.isHidden = true

        copyCmdButton.target = self
        copyCmdButton.action = #selector(copyCommand)
        copyCmdButton.bezelStyle = .rounded

        toggleRawButton.target = self
        toggleRawButton.action = #selector(toggleRawOutput)
        toggleRawButton.bezelStyle = .rounded

        stopButton.target = self
        stopButton.action = #selector(stopAction)
        stopButton.bezelStyle = .rounded

        okButton.target = self
        okButton.action = #selector(closeAction)
        okButton.bezelStyle = .rounded

        let footerSpacer = NSView()
        footerSpacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let footerRow = NSStackView(views: [copyCmdButton, toggleRawButton, footerSpacer, stopButton, okButton])
        footerRow.orientation = .horizontal
        footerRow.alignment = .centerY
        footerRow.spacing = 8
        footerRow.setContentHuggingPriority(.required, for: .vertical)

        let root = NSStackView(views: [headerRow, contentBox, notesLabel, footerRow])
        root.orientation = .vertical
        root.alignment = .leading
        root.spacing = 10
        root.edgeInsets = NSEdgeInsets(top: 14, left: 14, bottom: 12, right: 14)
        root.translatesAutoresizingMaskIntoConstraints = false

        let container = NSView()
        window.contentView = container
        container.addSubview(root)
        NSLayoutConstraint.activate([
            root.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            root.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            root.topAnchor.constraint(equalTo: container.topAnchor),
            root.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            headerRow.widthAnchor.constraint(equalTo: root.widthAnchor, constant: -28),
            subtitleLabel.widthAnchor.constraint(lessThanOrEqualTo: headerRow.widthAnchor, constant: -32),
            contentBox.widthAnchor.constraint(equalTo: root.widthAnchor, constant: -28),
            notesLabel.widthAnchor.constraint(equalTo: root.widthAnchor, constant: -28),
            footerRow.widthAnchor.constraint(equalTo: root.widthAnchor, constant: -28)
        ])

        beginAttempt(command: command, isRetry: false, onStop: onStop)
        window.center()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func cancelOperation(_ sender: Any?) {
        if isFinished {
            close()
        }
    }

    func beginAttempt(command: String, isRetry: Bool, onStop: @escaping () -> Void) {
        self.command = command
        self.onStop = onStop
        streamParser.reset()
        entries = []
        isFinished = false
        rawTextView.string = ""
        notesLabel.stringValue = ""
        notesLabel.isHidden = true

        window?.title = "更新 — \(targetTitle)（正在更新…）"
        statusTitleLabel.stringValue = isRetry ? "正在重试更新「\(targetTitle)」…" : "正在更新「\(targetTitle)」…"
        statusIconView.isHidden = true
        spinner.isHidden = false
        spinner.startAnimation(nil)

        setEmptyState(
            spinning: true,
            symbol: nil,
            color: nil,
            title: isRetry ? "正在重试连接版本库…" : "正在连接版本库并检查更新…",
            detail: "请稍候，收到更新记录后会自动显示在这里"
        )
        showRawOutput(false)
        table.reloadData()

        stopButton.isHidden = false
        stopButton.isEnabled = true
        okButton.isEnabled = false
        okButton.keyEquivalent = ""
    }

    func appendChunk(_ chunk: String) {
        rawTextView.string += chunk
        rawTextView.scrollToEndOfDocument(nil)
        let incoming = streamParser.append(chunk)
        guard !incoming.isEmpty else { return }
        entries.append(contentsOf: incoming)
        updateContentVisibility()
        table.reloadData()
        table.scrollRowToVisible(entries.count - 1)
        statusTitleLabel.stringValue = "正在更新「\(targetTitle)」… 已收到 \(entries.count) 项"
    }

    func finish(result: SvnResult, summary: UpdateSummary) {
        spinner.stopAnimation(nil)
        spinner.isHidden = true
        isFinished = true
        stopButton.isHidden = true
        stopButton.isEnabled = false
        okButton.isEnabled = true
        okButton.keyEquivalent = "\r"

        entries = summary.entries
        table.reloadData()
        rawTextView.string = result.combinedText.isEmpty ? "（无输出）" : result.combinedText

        if !summary.notes.isEmpty {
            notesLabel.stringValue = summary.notes.joined(separator: "\n")
            notesLabel.isHidden = false
        } else {
            notesLabel.isHidden = true
        }

        if result.cancelled {
            window?.title = "更新已停止 — \(targetTitle)"
            setStatusIcon("exclamationmark.triangle.fill", color: .systemOrange)
            statusTitleLabel.stringValue = entries.isEmpty
                ? "更新已停止"
                : "更新已停止 · 已处理 \(entries.count) 项"
            setEmptyState(
                spinning: false,
                symbol: "exclamationmark.triangle.fill",
                color: .systemOrange,
                title: "更新已手动停止",
                detail: ""
            )
            updateContentVisibility()
        } else if result.code != 0 {
            window?.title = "更新失败 — \(targetTitle)（退出码 \(result.code)）"
            setStatusIcon("xmark.circle.fill", color: .systemRed)
            statusTitleLabel.stringValue = "更新失败（退出码 \(result.code)）"
            setEmptyState(
                spinning: false,
                symbol: "xmark.circle.fill",
                color: .systemRed,
                title: "更新失败（退出码 \(result.code)）",
                detail: "请点击左下角「查看原始输出」查看错误详情"
            )
            showRawOutput(true)
        } else if summary.hasChanges {
            let revSuffix = summary.revision.map { " · r\($0)" } ?? ""
            window?.title = "更新完成 — \(targetTitle)\(revSuffix)"
            setStatusIcon("checkmark.circle.fill", color: .systemGreen)
            let counts = Dictionary(grouping: summary.entries, by: \.label)
                .map { "\($0.key) \($0.value.count)" }
                .sorted()
                .joined(separator: "、")
            let tail = summary.revision.map { "，当前 r\($0)" } ?? ""
            statusTitleLabel.stringValue = "更新完成：共 \(summary.entries.count) 项（\(counts)）\(tail)"
            updateContentVisibility()
        } else {
            let revSuffix = summary.revision.map { " · r\($0)" } ?? ""
            window?.title = "更新完成 — \(targetTitle)\(revSuffix)"
            setStatusIcon("checkmark.circle.fill", color: .systemGreen)
            if let revision = summary.revision {
                statusTitleLabel.stringValue = "已是最新版本（r\(revision)），没有文件需要更新"
                setEmptyState(
                    spinning: false,
                    symbol: "checkmark.circle.fill",
                    color: .systemGreen,
                    title: "已是最新版本（r\(revision)）",
                    detail: "当前目录没有需要更新的文件"
                )
            } else {
                statusTitleLabel.stringValue = "已是最新版本，没有文件需要更新"
                setEmptyState(
                    spinning: false,
                    symbol: "checkmark.circle.fill",
                    color: .systemGreen,
                    title: "已是最新版本",
                    detail: "当前目录没有需要更新的文件"
                )
            }
            updateContentVisibility()
        }
    }

    private func setStatusIcon(_ symbolName: String, color: NSColor) {
        if let symbol = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil) {
            let config = NSImage.SymbolConfiguration(pointSize: 16, weight: .semibold)
            statusIconView.image = symbol.withSymbolConfiguration(config) ?? symbol
            statusIconView.contentTintColor = color
            statusIconView.isHidden = false
        }
    }

    private func setEmptyState(
        spinning: Bool,
        symbol: String?,
        color: NSColor?,
        title: String,
        detail: String
    ) {
        if spinning {
            emptyIconView.isHidden = true
            emptySpinner.isHidden = false
            emptySpinner.startAnimation(nil)
        } else {
            emptySpinner.stopAnimation(nil)
            emptySpinner.isHidden = true
            if let symbol, let image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) {
                let config = NSImage.SymbolConfiguration(pointSize: 26, weight: .medium)
                emptyIconView.image = image.withSymbolConfiguration(config) ?? image
                emptyIconView.contentTintColor = color
                emptyIconView.isHidden = false
            } else {
                emptyIconView.isHidden = true
            }
        }
        emptyTitleLabel.stringValue = title
        emptyDetailLabel.stringValue = detail
        emptyDetailLabel.isHidden = detail.isEmpty
    }

    private func updateContentVisibility() {
        if isRawVisible {
            rawScroll.isHidden = false
            tableScroll.isHidden = true
            emptyBox.isHidden = true
        } else if entries.isEmpty {
            rawScroll.isHidden = true
            tableScroll.isHidden = true
            emptyBox.isHidden = false
        } else {
            rawScroll.isHidden = true
            tableScroll.isHidden = false
            emptyBox.isHidden = true
        }
    }

    private func showRawOutput(_ showRaw: Bool) {
        isRawVisible = showRaw
        updateContentVisibility()
        toggleRawButton.title = showRaw ? "查看变更列表" : "查看原始输出"
    }

    private func displayPath(for fullPath: String) -> String {
        let normalized = PathID.normalize(fullPath)
        if normalized == displayBasePath { return "." }
        let prefix = displayBasePath + "/"
        if normalized.hasPrefix(prefix) {
            return String(normalized.dropFirst(prefix.count))
        }
        return normalized
    }

    func numberOfRows(in tableView: NSTableView) -> Int { entries.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard entries.indices.contains(row) else { return nil }
        let entry = entries[row]
        let cell = NSTableCellView()
        if tableColumn?.identifier.rawValue == "action" {
            let field = NSTextField(labelWithString: entry.label)
            field.textColor = StatusColor.color(for: entry.action)
            field.font = NSFont.systemFont(ofSize: 12, weight: .medium)
            field.translatesAutoresizingMaskIntoConstraints = false
            cell.addSubview(field)
            NSLayoutConstraint.activate([
                field.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4),
                field.trailingAnchor.constraint(lessThanOrEqualTo: cell.trailingAnchor, constant: -4),
                field.centerYAnchor.constraint(equalTo: cell.centerYAnchor)
            ])
            return cell
        }
        let icon = NSWorkspace.shared.icon(forFile: entry.path)
        icon.size = NSSize(width: 16, height: 16)
        let iconView = NSImageView(image: icon)
        iconView.imageScaling = .scaleProportionallyDown
        iconView.translatesAutoresizingMaskIntoConstraints = false
        let field = NSTextField(labelWithString: displayPath(for: entry.path))
        field.lineBreakMode = .byTruncatingMiddle
        field.font = NSFont.systemFont(ofSize: 12)
        field.toolTip = entry.path
        field.translatesAutoresizingMaskIntoConstraints = false
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        cell.addSubview(iconView)
        cell.addSubview(field)
        NSLayoutConstraint.activate([
            iconView.widthAnchor.constraint(equalToConstant: 16),
            iconView.heightAnchor.constraint(equalToConstant: 16),
            iconView.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4),
            iconView.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            field.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 6),
            field.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -4),
            field.centerYAnchor.constraint(equalTo: cell.centerYAnchor)
        ])
        return cell
    }

    @objc private func revealEntry() {
        let row = table.clickedRow
        guard entries.indices.contains(row) else { return }
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: entries[row].path)])
    }

    @objc private func copyCommand() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(command, forType: .string)
    }

    @objc private func toggleRawOutput() {
        showRawOutput(!isRawVisible)
    }

    @objc private func stopAction() {
        stopButton.isEnabled = false
        statusTitleLabel.stringValue = "正在停止更新…"
        onStop?()
    }

    @objc private func closeAction() {
        if isFinished { close() }
    }
}
