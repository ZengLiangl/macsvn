import AppKit

/// 支持将文件夹直接拖入主窗口登记为 SVN 工作副本。
private final class DropTargetView: NSView {
    var onDropDirectories: (([String]) -> Void)?
    private var isHighlighted = false {
        didSet { needsDisplay = true }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        registerForDraggedTypes([.fileURL])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard !extractDirectories(from: sender).isEmpty else { return [] }
        isHighlighted = true
        return .copy
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        isHighlighted = false
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        !extractDirectories(from: sender).isEmpty
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        isHighlighted = false
        let dirs = extractDirectories(from: sender)
        guard !dirs.isEmpty else { return false }
        onDropDirectories?(dirs)
        return true
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard isHighlighted else { return }
        NSColor.controlAccentColor.withAlphaComponent(0.08).setFill()
        bounds.fill()
        NSColor.controlAccentColor.setStroke()
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 3, dy: 3), xRadius: 8, yRadius: 8)
        path.lineWidth = 2
        path.stroke()
    }

    private func extractDirectories(from info: NSDraggingInfo) -> [String] {
        guard let urls = info.draggingPasteboard.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) as? [URL] else { return [] }

        let fm = FileManager.default
        return urls.compactMap { url in
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
                return url.path
            }
            return nil
        }
    }
}

final class MainWindowController: NSWindowController, NSTableViewDataSource, NSTableViewDelegate {
    private let database: AppDatabase
    private let table = NSTableView()
    private let emptyHintLabel = NSTextField(wrappingLabelWithString: "将 SVN 工作副本文件夹拖到这里，或点击右上角「登记…」「检出…」开始使用。")
    private let subtitleLabel = NSTextField(labelWithString: "")
    private let statusLabel = NSTextField(labelWithString: "就绪")

    // 顶部环境引导横幅（全部就绪后自动隐藏）
    private let bannerBox = NSBox()
    private let bannerTitleLabel = NSTextField(labelWithString: "")
    private let bannerDetailLabel = NSTextField(wrappingLabelWithString: "")
    private let bannerPrimaryButton = NSButton(title: "", target: nil, action: nil)
    private let bannerSecondaryButton = NSButton(title: "", target: nil, action: nil)
    private var bannerPrimaryHandler: (() -> Void)?
    private var bannerSecondaryHandler: (() -> Void)?

    // 依赖选中项的底部操作按钮
    private var selectionButtons: [NSButton] = []

    private var copies: [WorkingCopy] = []
    private var statusFile = StatusFile()

    init(database: AppDatabase) {
        self.database = database
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 820, height: 520),
            styleMask: [.titled, .closable, .resizable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = "macsvn v\(AppVersionInfo.shortVersion)"
        window.minSize = NSSize(width: 680, height: 400)
        super.init(window: window)

        let dropView = DropTargetView(frame: window.contentLayoutRect)
        dropView.onDropDirectories = { dirs in
            for dir in dirs {
                CommandCenter.shared.register(paths: [dir])
            }
        }
        window.contentView = dropView

        // 1. 顶部栏
        let titleLabel = NSTextField(labelWithString: "工作副本")
        titleLabel.font = NSFont.boldSystemFont(ofSize: 16)
        subtitleLabel.font = NSFont.systemFont(ofSize: 12)
        subtitleLabel.textColor = .secondaryLabelColor
        let titleStack = NSStackView(views: [titleLabel, subtitleLabel])
        titleStack.orientation = .vertical
        titleStack.alignment = .leading
        titleStack.spacing = 2

        let regBtn = NSButton(title: "登记…", target: self, action: #selector(register))
        let coBtn = NSButton(title: "检出…", target: self, action: #selector(checkout))
        let repoBtn = NSButton(title: "版本库…", target: self, action: #selector(openRepoBrowser))
        let refreshAllBtn = NSButton(title: "刷新全部", target: self, action: #selector(refreshAll))
        let prefsBtn = NSButton(title: "偏好设置…", target: self, action: #selector(openPreferences))
        let headerActions = NSStackView(views: [regBtn, coBtn, repoBtn, refreshAllBtn, prefsBtn])
        headerActions.orientation = .horizontal
        headerActions.spacing = 8

        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let headerRow = NSStackView(views: [titleStack, spacer, headerActions])
        headerRow.orientation = .horizontal
        headerRow.alignment = .centerY

        // 2. 智能引导横幅
        configureBanner()

        // 3. 工作副本表格
        table.dataSource = self
        table.delegate = self
        table.usesAlternatingRowBackgroundColors = true
        table.rowHeight = 28
        table.allowsMultipleSelection = true
        table.doubleAction = #selector(reveal)
        table.target = self
        table.menu = buildTableContextMenu()

        let nameCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("name"))
        nameCol.title = "名称"
        nameCol.width = 140
        let stateCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("state"))
        stateCol.title = "状态"
        stateCol.width = 96
        let revCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("rev"))
        revCol.title = "版本"
        revCol.width = 64
        let pathCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("path"))
        pathCol.title = "本地路径"
        pathCol.width = 240
        let urlCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("url"))
        urlCol.title = "版本库 URL"
        urlCol.width = 220
        for col in [nameCol, stateCol, revCol, pathCol, urlCol] {
            table.addTableColumn(col)
        }

        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        scroll.translatesAutoresizingMaskIntoConstraints = false

        emptyHintLabel.font = NSFont.systemFont(ofSize: 13)
        emptyHintLabel.textColor = .secondaryLabelColor
        emptyHintLabel.alignment = .center
        emptyHintLabel.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(emptyHintLabel)
        NSLayoutConstraint.activate([
            emptyHintLabel.centerXAnchor.constraint(equalTo: scroll.centerXAnchor),
            emptyHintLabel.centerYAnchor.constraint(equalTo: scroll.centerYAnchor),
            emptyHintLabel.widthAnchor.constraint(lessThanOrEqualTo: scroll.widthAnchor, constant: -48)
        ])

        // 4. 底部操作栏
        let leftOps: [(String, Selector)] = [
            ("更新", #selector(update)),
            ("提交…", #selector(commit)),
            ("检视修改", #selector(changes)),
            ("日志…", #selector(showLog)),
            ("清理…", #selector(cleanup)),
            ("刷新图标", #selector(refresh))
        ]
        let rightOps: [(String, Selector)] = [
            ("在访达中显示", #selector(reveal)),
            ("移除", #selector(remove))
        ]
        let leftButtons = leftOps.map { title, action -> NSButton in
            let btn = NSButton(title: title, target: self, action: action)
            selectionButtons.append(btn)
            return btn
        }
        let rightButtons = rightOps.map { title, action -> NSButton in
            let btn = NSButton(title: title, target: self, action: action)
            selectionButtons.append(btn)
            return btn
        }
        let leftGroup = NSStackView(views: leftButtons)
        leftGroup.orientation = .horizontal
        leftGroup.spacing = 6
        let rightGroup = NSStackView(views: rightButtons)
        rightGroup.orientation = .horizontal
        rightGroup.spacing = 6
        let midSpacer = NSView()
        midSpacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let actionsRow = NSStackView(views: [leftGroup, midSpacer, rightGroup])
        actionsRow.orientation = .horizontal
        actionsRow.alignment = .centerY

        // 5. 状态栏
        statusLabel.font = NSFont.systemFont(ofSize: 11)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.lineBreakMode = .byTruncatingTail

        let root = NSStackView(views: [headerRow, bannerBox, scroll, actionsRow, statusLabel])
        root.orientation = .vertical
        root.alignment = .leading
        root.spacing = 12
        root.edgeInsets = NSEdgeInsets(top: 16, left: 16, bottom: 12, right: 16)
        root.translatesAutoresizingMaskIntoConstraints = false

        dropView.addSubview(root)
        NSLayoutConstraint.activate([
            root.leadingAnchor.constraint(equalTo: dropView.leadingAnchor),
            root.trailingAnchor.constraint(equalTo: dropView.trailingAnchor),
            root.topAnchor.constraint(equalTo: dropView.topAnchor),
            root.bottomAnchor.constraint(equalTo: dropView.bottomAnchor),
            headerRow.widthAnchor.constraint(equalTo: root.widthAnchor, constant: -32),
            bannerBox.widthAnchor.constraint(equalTo: root.widthAnchor, constant: -32),
            scroll.widthAnchor.constraint(equalTo: root.widthAnchor, constant: -32),
            scroll.heightAnchor.constraint(greaterThanOrEqualToConstant: 200),
            actionsRow.widthAnchor.constraint(equalTo: root.widthAnchor, constant: -32),
            statusLabel.widthAnchor.constraint(equalTo: root.widthAnchor, constant: -32)
        ])

        reload()
        refreshEnvironmentBanner()
        window.center()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    private func configureBanner() {
        bannerBox.boxType = .custom
        bannerBox.cornerRadius = 8
        bannerBox.borderWidth = 1
        bannerBox.borderColor = NSColor.separatorColor
        bannerBox.fillColor = NSColor.controlBackgroundColor
        bannerBox.contentViewMargins = NSSize(width: 12, height: 10)

        bannerTitleLabel.font = NSFont.boldSystemFont(ofSize: 12)
        bannerDetailLabel.font = NSFont.systemFont(ofSize: 11)
        bannerDetailLabel.textColor = .secondaryLabelColor
        bannerDetailLabel.maximumNumberOfLines = 2

        bannerPrimaryButton.bezelStyle = .rounded
        bannerPrimaryButton.target = self
        bannerPrimaryButton.action = #selector(bannerPrimaryTapped)

        bannerSecondaryButton.bezelStyle = .rounded
        bannerSecondaryButton.target = self
        bannerSecondaryButton.action = #selector(bannerSecondaryTapped)

        let textStack = NSStackView(views: [bannerTitleLabel, bannerDetailLabel])
        textStack.orientation = .vertical
        textStack.alignment = .leading
        textStack.spacing = 2

        let btnStack = NSStackView(views: [bannerSecondaryButton, bannerPrimaryButton])
        btnStack.orientation = .horizontal
        btnStack.spacing = 8

        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)

        let row = NSStackView(views: [textStack, spacer, btnStack])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 12
        row.translatesAutoresizingMaskIntoConstraints = false

        bannerBox.contentView = row
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: bannerBox.leadingAnchor, constant: 12),
            row.trailingAnchor.constraint(equalTo: bannerBox.trailingAnchor, constant: -12),
            row.topAnchor.constraint(equalTo: bannerBox.topAnchor, constant: 8),
            row.bottomAnchor.constraint(equalTo: bannerBox.bottomAnchor, constant: -8)
        ])
    }

    private func buildTableContextMenu() -> NSMenu {
        let menu = NSMenu()
        let primaryItems: [(String, Selector)] = [
            ("更新", #selector(update)),
            ("更新至指定版本…", #selector(updateToRev)),
            ("提交…", #selector(commit)),
            ("检视修改", #selector(changes)),
            ("日志…", #selector(showLog)),
            ("显示信息", #selector(showInfo))
        ]
        for (title, action) in primaryItems {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self
            menu.addItem(item)
        }
        menu.addItem(.separator())

        let advancedItems: [(String, Selector)] = [
            ("浏览版本库…", #selector(openRepoBrowser)),
            ("属性…", #selector(showProperties)),
            ("切换…", #selector(switchBranch)),
            ("创建分支 / 标签…", #selector(createBranch)),
            ("合并…", #selector(mergeBranch)),
            ("合并信息…", #selector(showMergeInfo)),
            ("重定位…", #selector(relocateRepo)),
            ("搁置项管理…", #selector(manageShelves)),
            ("应用补丁…", #selector(applyPatch)),
            ("导出…", #selector(exportWC)),
            ("清理…", #selector(cleanup)),
            ("升级工作副本…", #selector(upgradeWC)),
            ("刷新图标", #selector(refresh))
        ]
        for (title, action) in advancedItems {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self
            menu.addItem(item)
        }
        menu.addItem(.separator())
        let revealItem = NSMenuItem(title: "在访达中显示", action: #selector(reveal), keyEquivalent: "")
        revealItem.target = self
        menu.addItem(revealItem)

        let copyURLItem = NSMenuItem(title: "复制 URL", action: #selector(copyURL), keyEquivalent: "")
        copyURLItem.target = self
        menu.addItem(copyURLItem)

        menu.addItem(.separator())
        let removeItem = NSMenuItem(title: "从列表移除", action: #selector(remove), keyEquivalent: "")
        removeItem.target = self
        menu.addItem(removeItem)
        return menu
    }

    func reload() {
        let selectedBefore = Set(selectedPaths())
        copies = database.loadWorkingCopies()
        statusFile = database.loadStatus()
        table.reloadData()

        // 保持原有选中行，不因为后台状态刷新丢失焦点
        let indices = IndexSet(copies.enumerated().compactMap { idx, wc in
            selectedBefore.contains(wc.path) ? idx : nil
        })
        if !indices.isEmpty {
            table.selectRowIndexes(indices, byExtendingSelection: false)
        }

        emptyHintLabel.isHidden = !copies.isEmpty
        let resident = database.loadSettings().showMenuBarItem
        subtitleLabel.stringValue = copies.isEmpty
            ? "尚未登记工作副本 · 支持直接拖入文件夹"
            : (resident ? "共 \(copies.count) 个工作副本 · 关闭窗口后在菜单栏常驻" : "共 \(copies.count) 个工作副本")
        updateSelectionButtons()
    }

    func refreshEnvironmentBanner() {
        let status = ExtensionDiagnostics.check(database: database)
        if !status.isInApplications {
            showBanner(
                title: "建议移至「应用程序」文件夹",
                detail: "当前应用不在 /Applications/macsvn.app，访达扩展可能无法稳定加载。",
                primaryTitle: "移至应用程序",
                primary: { ExtensionDiagnostics.moveToApplicationsAndRelaunch() },
                secondaryTitle: "忽略",
                secondary: { [weak self] in self?.bannerBox.isHidden = true }
            )
        } else if !status.svnAvailable {
            showBanner(
                title: "尚未检测到 svn 可执行文件",
                detail: "当前路径不可用（\(status.svnPath)），请安装 Subversion（如 brew install svn）或在偏好设置中指定路径。",
                primaryTitle: "偏好设置…",
                primary: { [weak self] in self?.openPreferences() },
                secondaryTitle: "重新检测",
                secondary: { [weak self] in self?.refreshEnvironmentBanner() }
            )
        } else if !status.finderSyncRegistered {
            showBanner(
                title: "访达扩展尚未登记",
                detail: "点击一键登记后，再在系统设置中勾选「访达」即可启用右键菜单与角标。",
                primaryTitle: "一键登记扩展",
                primary: { [weak self] in
                    ExtensionDiagnostics.registerFinderSync { _ in
                        self?.refreshEnvironmentBanner()
                    }
                },
                secondaryTitle: "打开系统设置",
                secondary: { ExtensionDiagnostics.openExtensionSettings() }
            )
        } else if !status.finderSyncEnabled {
            showBanner(
                title: "请在系统设置中启用访达扩展",
                detail: "前往「扩展 → macsvn 扩展」勾选「访达 / Finder」，完成后点击「重启访达」。",
                primaryTitle: "打开扩展设置",
                primary: { ExtensionDiagnostics.openExtensionSettings() },
                secondaryTitle: "重启访达",
                secondary: { [weak self] in
                    ExtensionDiagnostics.restartFinder()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                        self?.refreshEnvironmentBanner()
                    }
                }
            )
        } else {
            bannerBox.isHidden = true
        }
    }

    private func showBanner(
        title: String,
        detail: String,
        primaryTitle: String,
        primary: @escaping () -> Void,
        secondaryTitle: String?,
        secondary: (() -> Void)?
    ) {
        bannerTitleLabel.stringValue = title
        bannerDetailLabel.stringValue = detail
        bannerPrimaryButton.title = primaryTitle
        bannerPrimaryHandler = primary
        if let secondaryTitle, let secondary {
            bannerSecondaryButton.title = secondaryTitle
            bannerSecondaryButton.isHidden = false
            bannerSecondaryHandler = secondary
        } else {
            bannerSecondaryButton.isHidden = true
            bannerSecondaryHandler = nil
        }
        bannerBox.isHidden = false
    }

    func setStatus(_ text: String) {
        statusLabel.stringValue = text
    }

    func numberOfRows(in tableView: NSTableView) -> Int { copies.count }

    func tableViewSelectionDidChange(_ notification: Notification) {
        updateSelectionButtons()
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard copies.indices.contains(row) else { return nil }
        let copy = copies[row]
        let id = tableColumn?.identifier.rawValue ?? ""
        let text: String
        var color: NSColor = .labelColor

        switch id {
        case "name":
            text = URL(fileURLWithPath: copy.path).lastPathComponent
        case "state":
            let count = changedCount(for: copy.path)
            if !statusFile.isScanned(copy.path) {
                text = "扫描中…"
                color = .secondaryLabelColor
            } else if count == 0 {
                text = "干净"
                color = .systemGreen
            } else {
                text = "\(count) 项改动"
                color = .systemOrange
            }
        case "rev":
            text = copy.revision.isEmpty ? "—" : "r\(copy.revision)"
            color = .secondaryLabelColor
        case "url":
            text = URLDisplay.decode(copy.url)
            color = .secondaryLabelColor
        default:
            text = copy.path
            color = .secondaryLabelColor
        }

        let field = NSTextField(labelWithString: text)
        field.textColor = color
        field.lineBreakMode = .byTruncatingMiddle
        field.font = id == "name" ? NSFont.systemFont(ofSize: 13, weight: .medium) : NSFont.systemFont(ofSize: 12)
        return field
    }

    private func changedCount(for root: String) -> Int {
        statusFile.changeCount(for: root)
    }

    func selectedPaths() -> [String] {
        var rows = table.selectedRowIndexes
        if rows.isEmpty, table.clickedRow >= 0 {
            rows = IndexSet(integer: table.clickedRow)
        }
        return rows.compactMap { index in
            copies.indices.contains(index) ? copies[index].path : nil
        }
    }

    private func updateSelectionButtons() {
        let hasSelection = !table.selectedRowIndexes.isEmpty
        selectionButtons.forEach { $0.isEnabled = hasSelection }
    }

    @objc private func bannerPrimaryTapped() { bannerPrimaryHandler?() }
    @objc private func bannerSecondaryTapped() { bannerSecondaryHandler?() }

    @objc private func openPreferences() {
        (NSApp.delegate as? AppDelegate)?.openPreferences()
    }

    @objc private func register() { CommandCenter.shared.register(paths: []) }
    @objc private func checkout() { CommandCenter.shared.perform(CommandInvocation(action: .checkout, paths: [])) }
    @objc private func refreshAll() { CommandCenter.shared.perform(CommandInvocation(action: .refresh, paths: [])) }

    @objc private func remove() {
        for path in selectedPaths() {
            database.removeWorkingCopy(path: path)
        }
        reload()
        CommandCenter.shared.monitor?.rewatch()
        refreshEnvironmentBanner()
    }

    @objc private func reveal() {
        let paths = selectedPaths()
        guard !paths.isEmpty else { return }
        paths.map { URL(fileURLWithPath: $0) }.forEach { NSWorkspace.shared.activateFileViewerSelecting([$0]) }
    }

    @objc private func copyURL() { run(.copyURL) }
    @objc private func update() { run(.update) }
    @objc private func updateToRev() { run(.updateToRevision) }
    @objc private func commit() { run(.commit) }
    @objc private func showLog() { run(.log) }
    @objc private func showInfo() { run(.info) }
    @objc private func changes() { run(.changes) }
    @objc private func cleanup() { run(.cleanup) }
    @objc private func refresh() { run(.refresh) }
    @objc private func showProperties() { run(.properties) }
    @objc private func switchBranch() { run(.switchURL) }
    @objc private func createBranch() { run(.branch) }
    @objc private func mergeBranch() { run(.merge) }
    @objc private func showMergeInfo() { run(.mergeinfo) }
    @objc private func relocateRepo() { run(.relocate) }
    @objc private func manageShelves() { run(.manageShelves) }
    @objc private func applyPatch() { run(.applyPatch) }
    @objc private func exportWC() { run(.exportWC) }
    @objc private func upgradeWC() { run(.upgradeWC) }
    @objc private func openRepoBrowser() {
        let paths = selectedPaths()
        CommandCenter.shared.perform(CommandInvocation(action: .repoBrowser, paths: paths))
    }

    private func run(_ action: SvnAction) {
        let paths = selectedPaths()
        guard !paths.isEmpty else {
            Dialog.info("未选择工作副本", "先在列表里选一个工作副本。")
            return
        }
        CommandCenter.shared.perform(CommandInvocation(action: action, paths: paths))
    }
}
