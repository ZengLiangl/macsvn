import AppKit

final class PreferencesWindowController: NSWindowController {
    private let database: AppDatabase
    private let onChanged: () -> Void

    // 通用
    private let pathField = NSTextField()
    private let svnStateLabel = NSTextField(labelWithString: "")
    private let diffToolField = NSTextField()
    private let launchAtLoginBox = NSButton(checkboxWithTitle: "开机时在后台启动", target: nil, action: nil)
    private let showMenuBarBox = NSButton(checkboxWithTitle: "在顶部菜单栏常驻图标", target: nil, action: nil)
    private let hideDockBox = NSButton(checkboxWithTitle: "关闭窗口后隐藏程序坞（Dock）图标", target: nil, action: nil)
    private let hideProgressBox = NSButton(checkboxWithTitle: "命令成功时不弹执行窗口（失败才弹）", target: nil, action: nil)

    // 访达菜单
    private let promoteItems: [(SvnAction, NSButton)] = [
        (.commit, NSButton(checkboxWithTitle: "提交", target: nil, action: nil)),
        (.update, NSButton(checkboxWithTitle: "更新", target: nil, action: nil)),
        (.diffBase, NSButton(checkboxWithTitle: "比较", target: nil, action: nil)),
        (.paste, NSButton(checkboxWithTitle: "粘贴", target: nil, action: nil)),
        (.lock, NSButton(checkboxWithTitle: "加锁 / 解锁", target: nil, action: nil))
    ]
    private let pathPickItems: [(SvnAction, NSButton)] = [
        (.add, NSButton(checkboxWithTitle: "添加", target: nil, action: nil)),
        (.deleteVersioned, NSButton(checkboxWithTitle: "删除", target: nil, action: nil)),
        (.revert, NSButton(checkboxWithTitle: "恢复", target: nil, action: nil)),
        (.lock, NSButton(checkboxWithTitle: "加锁", target: nil, action: nil))
    ]
    private let toolbarSelectionBox = NSButton(checkboxWithTitle: "访达工具栏按钮作用于当前选中项（取消则作用于当前目录）", target: nil, action: nil)
    private let showNormalBadgeBox = NSButton(checkboxWithTitle: "为无改动的已版本化项目显示绿色 ✓ 角标", target: nil, action: nil)
    private let showAdvancedMenuBox = NSButton(checkboxWithTitle: "在访达右键菜单中显示高级操作（分支、合并、属性、搁置、补丁等）", target: nil, action: nil)

    // 访达扩展与诊断
    private let appLocationLabel = NSTextField(labelWithString: "")
    private let svnDiagLabel = NSTextField(labelWithString: "")
    private let extDiagLabel = NSTextField(labelWithString: "")
    private let wcDiagLabel = NSTextField(labelWithString: "")
    private let moveToAppsButton = NSButton(title: "移至「应用程序」", target: nil, action: nil)

    // 关于与更新
    private let autoUpdateBox = NSButton(checkboxWithTitle: "启动时自动检查新版本", target: nil, action: nil)
    private let updateStatusLabel = NSTextField(labelWithString: "")

    init(database: AppDatabase, onChanged: @escaping () -> Void) {
        self.database = database
        self.onChanged = onChanged

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 580, height: 420),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "偏好设置"
        super.init(window: window)

        let tabs = NSTabView()
        tabs.translatesAutoresizingMaskIntoConstraints = false

        let generalItem = NSTabViewItem(identifier: "general")
        generalItem.label = "通用"
        generalItem.view = buildGeneralTab()
        tabs.addTabViewItem(generalItem)

        let finderItem = NSTabViewItem(identifier: "finder")
        finderItem.label = "访达菜单"
        finderItem.view = buildFinderTab()
        tabs.addTabViewItem(finderItem)

        let diagItem = NSTabViewItem(identifier: "diagnostics")
        diagItem.label = "扩展与诊断"
        diagItem.view = buildDiagnosticsTab()
        tabs.addTabViewItem(diagItem)

        let aboutItem = NSTabViewItem(identifier: "about")
        aboutItem.label = "关于与更新"
        aboutItem.view = buildAboutTab()
        tabs.addTabViewItem(aboutItem)

        let container = NSView()
        container.addSubview(tabs)
        window.contentView = container
        NSLayoutConstraint.activate([
            tabs.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 16),
            tabs.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -16),
            tabs.topAnchor.constraint(equalTo: container.topAnchor, constant: 12),
            tabs.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -16)
        ])

        reload()
        window.center()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func reload() {
        let settings = database.loadSettings()
        pathField.stringValue = settings.svnPath
        diffToolField.stringValue = settings.externalDiffTool
        launchAtLoginBox.state = LaunchAtLogin.isEnabled ? .on : .off
        showMenuBarBox.state = settings.showMenuBarItem ? .on : .off
        hideDockBox.state = settings.hideDockWhenNoWindows ? .on : .off
        hideProgressBox.state = settings.hideProgressOnSuccess ? .on : .off
        toolbarSelectionBox.state = settings.toolbarUsesSelection ? .on : .off
        showNormalBadgeBox.state = settings.showNormalBadge ? .on : .off
        showAdvancedMenuBox.state = settings.showAdvancedMenuActions ? .on : .off
        autoUpdateBox.state = settings.autoCheckUpdates ? .on : .off

        for (action, box) in promoteItems {
            box.state = settings.promotes(action) ? .on : .off
        }
        for (action, box) in pathPickItems {
            box.state = settings.asksForPaths(action) ? .on : .off
        }
        updateSvnStateLabel()
        refreshDiagnostics()
    }

    func refreshDiagnostics() {
        let status = ExtensionDiagnostics.check(database: database)
        appLocationLabel.stringValue = status.isInApplications
            ? "✅ 安装位置：/Applications/macsvn.app"
            : "⚠️ 安装位置：当前不在 /Applications/macsvn.app（可能影响访达扩展加载）"
        moveToAppsButton.isHidden = status.isInApplications

        svnDiagLabel.stringValue = status.svnAvailable
            ? "✅ svn 可执行文件：\(status.svnPath)"
            : "❌ svn 不可用：\(status.svnPath)"

        if status.finderSyncEnabled {
            extDiagLabel.stringValue = "✅ 访达扩展：已登记并启用（local.macsvn.FinderSync）"
        } else if status.finderSyncRegistered {
            extDiagLabel.stringValue = "⚠️ 访达扩展：已登记，但未在系统设置中勾选「访达」"
        } else {
            extDiagLabel.stringValue = "❌ 访达扩展：尚未被系统登记"
        }

        wcDiagLabel.stringValue = status.workingCopyCount > 0
            ? "✅ 工作副本：已登记 \(status.workingCopyCount) 个"
            : "ℹ️ 工作副本：尚未登记（登记后才会在对应目录显示右键菜单）"
    }

    private func buildGeneralTab() -> NSView {
        pathField.placeholderString = "/opt/homebrew/bin/svn"
        diffToolField.placeholderString = "留空使用内置并排比较，例如 /usr/bin/opendiff"

        let detectBtn = NSButton(title: "自动探测", target: self, action: #selector(detectSvn))
        let browseSvnBtn = NSButton(title: "浏览…", target: self, action: #selector(browseSvn))
        let saveSvnBtn = NSButton(title: "应用", target: self, action: #selector(saveSvnPath))
        let svnRow = NSStackView(views: [pathField, detectBtn, browseSvnBtn, saveSvnBtn])
        svnRow.orientation = .horizontal
        svnRow.spacing = 6

        svnStateLabel.font = NSFont.systemFont(ofSize: 11)
        svnStateLabel.textColor = .secondaryLabelColor

        let browseDiffBtn = NSButton(title: "浏览…", target: self, action: #selector(browseDiffTool))
        let saveDiffBtn = NSButton(title: "应用", target: self, action: #selector(saveSettings))
        let diffRow = NSStackView(views: [diffToolField, browseDiffBtn, saveDiffBtn])
        diffRow.orientation = .horizontal
        diffRow.spacing = 6

        launchAtLoginBox.target = self
        launchAtLoginBox.action = #selector(toggleLaunchAtLogin)
        showMenuBarBox.target = self
        showMenuBarBox.action = #selector(saveSettings)
        hideDockBox.target = self
        hideDockBox.action = #selector(saveSettings)
        hideProgressBox.target = self
        hideProgressBox.action = #selector(saveSettings)

        let stack = NSStackView(views: [
            sectionHeader("Subversion 可执行文件"),
            svnRow,
            svnStateLabel,
            spacer(8),
            sectionHeader("外部比较工具"),
            diffRow,
            spacer(8),
            sectionHeader("行为"),
            showMenuBarBox,
            hideDockBox,
            launchAtLoginBox,
            hideProgressBox
        ])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.edgeInsets = NSEdgeInsets(top: 16, left: 16, bottom: 16, right: 16)
        stack.translatesAutoresizingMaskIntoConstraints = false

        let wrapper = NSView()
        wrapper.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: wrapper.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: wrapper.trailingAnchor),
            stack.topAnchor.constraint(equalTo: wrapper.topAnchor),
            svnRow.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -32),
            diffRow.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -32)
        ])
        return wrapper
    }

    private func buildFinderTab() -> NSView {
        for (_, box) in promoteItems {
            box.target = self
            box.action = #selector(saveSettings)
        }
        for (_, box) in pathPickItems {
            box.target = self
            box.action = #selector(saveSettings)
        }
        toolbarSelectionBox.target = self
        toolbarSelectionBox.action = #selector(saveSettings)
        showNormalBadgeBox.target = self
        showNormalBadgeBox.action = #selector(saveSettings)
        showAdvancedMenuBox.target = self
        showAdvancedMenuBox.action = #selector(saveSettings)

        let promoteRow = NSStackView(views: promoteItems.map(\.1))
        promoteRow.orientation = .horizontal
        promoteRow.spacing = 12

        let pathPickRow = NSStackView(views: pathPickItems.map(\.1))
        pathPickRow.orientation = .horizontal
        pathPickRow.spacing = 12

        let note = NSTextField(wrappingLabelWithString: "提示：按住 Shift 点击右键菜单项可临时反转「执行前先选路径」的行为。iCloud 云盘与第三方网盘目录由系统 File Provider 接管，访达不会显示 Finder Sync 菜单，可在主窗口直接操作。")
        note.font = NSFont.systemFont(ofSize: 11)
        note.textColor = .secondaryLabelColor
        note.maximumNumberOfLines = 4

        let stack = NSStackView(views: [
            sectionHeader("提到访达一级右键菜单的动作"),
            promoteRow,
            spacer(8),
            sectionHeader("执行前弹出「选择路径」确认窗口"),
            pathPickRow,
            spacer(8),
            sectionHeader("访达工具栏与角标"),
            toolbarSelectionBox,
            showNormalBadgeBox,
            showAdvancedMenuBox,
            spacer(8),
            note
        ])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.edgeInsets = NSEdgeInsets(top: 16, left: 16, bottom: 16, right: 16)
        stack.translatesAutoresizingMaskIntoConstraints = false

        let wrapper = NSView()
        wrapper.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: wrapper.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: wrapper.trailingAnchor),
            stack.topAnchor.constraint(equalTo: wrapper.topAnchor),
            note.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -32)
        ])
        return wrapper
    }

    private func buildDiagnosticsTab() -> NSView {
        for label in [appLocationLabel, svnDiagLabel, extDiagLabel, wcDiagLabel] {
            label.font = NSFont.systemFont(ofSize: 12)
            label.lineBreakMode = .byTruncatingMiddle
        }

        moveToAppsButton.target = self
        moveToAppsButton.action = #selector(moveToApplications)

        let registerExtBtn = NSButton(title: "一键登记扩展", target: self, action: #selector(registerExtension))
        let openSettingsBtn = NSButton(title: "打开系统扩展设置", target: self, action: #selector(openExtensionSettings))
        let restartFinderBtn = NSButton(title: "重启访达", target: self, action: #selector(restartFinder))
        let refreshBtn = NSButton(title: "重新检测", target: self, action: #selector(recheck))
        let logBtn = NSButton(title: "查看运行日志", target: self, action: #selector(revealLog))

        let row1 = NSStackView(views: [moveToAppsButton, registerExtBtn, openSettingsBtn])
        row1.orientation = .horizontal
        row1.spacing = 8

        let row2 = NSStackView(views: [restartFinderBtn, refreshBtn, logBtn])
        row2.orientation = .horizontal
        row2.spacing = 8

        let tip = NSTextField(wrappingLabelWithString: "在「系统设置 → 隐私与安全性 → 扩展」中，点进「macsvn 扩展」并勾选「访达 / Finder」（不要只开「文件提供程序」），勾选后点击上方「重启访达」即可生效。")
        tip.font = NSFont.systemFont(ofSize: 11)
        tip.textColor = .secondaryLabelColor
        tip.maximumNumberOfLines = 4

        let stack = NSStackView(views: [
            sectionHeader("环境自检"),
            appLocationLabel,
            svnDiagLabel,
            extDiagLabel,
            wcDiagLabel,
            spacer(8),
            row1,
            row2,
            spacer(8),
            tip
        ])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.edgeInsets = NSEdgeInsets(top: 16, left: 16, bottom: 16, right: 16)
        stack.translatesAutoresizingMaskIntoConstraints = false

        let wrapper = NSView()
        wrapper.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: wrapper.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: wrapper.trailingAnchor),
            stack.topAnchor.constraint(equalTo: wrapper.topAnchor),
            tip.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -32)
        ])
        return wrapper
    }

    private func buildAboutTab() -> NSView {
        let iconView = NSImageView()
        iconView.image = NSApp.applicationIconImage
        iconView.imageScaling = .scaleProportionallyUpOrDown
        iconView.widthAnchor.constraint(equalToConstant: 56).isActive = true
        iconView.heightAnchor.constraint(equalToConstant: 56).isActive = true

        let nameLabel = NSTextField(labelWithString: "macsvn")
        nameLabel.font = NSFont.boldSystemFont(ofSize: 18)
        let versionLabel = NSTextField(labelWithString: "版本：\(AppVersionInfo.fullDisplay)")
        versionLabel.font = NSFont.systemFont(ofSize: 13)
        let archLabel = NSTextField(labelWithString: "架构：\(AppVersionInfo.archDisplayName)")
        archLabel.font = NSFont.systemFont(ofSize: 12)
        archLabel.textColor = .secondaryLabelColor

        let infoStack = NSStackView(views: [nameLabel, versionLabel, archLabel])
        infoStack.orientation = .vertical
        infoStack.alignment = .leading
        infoStack.spacing = 3

        let headerRow = NSStackView(views: [iconView, infoStack])
        headerRow.orientation = .horizontal
        headerRow.alignment = .centerY
        headerRow.spacing = 14

        autoUpdateBox.target = self
        autoUpdateBox.action = #selector(saveSettings)

        let checkBtn = NSButton(title: "立即检查更新…", target: self, action: #selector(checkUpdatesNow))
        checkBtn.bezelStyle = .rounded
        let repoBtn = NSButton(title: "访问 GitHub 仓库", target: self, action: #selector(openGitHubRepo))
        let btnRow = NSStackView(views: [checkBtn, repoBtn])
        btnRow.orientation = .horizontal
        btnRow.spacing = 8

        updateStatusLabel.font = NSFont.systemFont(ofSize: 12)
        updateStatusLabel.textColor = .secondaryLabelColor
        updateStatusLabel.stringValue = "更新源：github.com/\(AppVersionInfo.githubRepo)"

        let stack = NSStackView(views: [
            headerRow,
            spacer(10),
            sectionHeader("软件更新"),
            autoUpdateBox,
            btnRow,
            updateStatusLabel
        ])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: 18, left: 18, bottom: 16, right: 18)
        stack.translatesAutoresizingMaskIntoConstraints = false

        let wrapper = NSView()
        wrapper.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: wrapper.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: wrapper.trailingAnchor),
            stack.topAnchor.constraint(equalTo: wrapper.topAnchor)
        ])
        return wrapper
    }

    private func sectionHeader(_ title: String) -> NSTextField {
        let label = NSTextField(labelWithString: title)
        label.font = NSFont.boldSystemFont(ofSize: 13)
        return label
    }

    private func spacer(_ height: CGFloat) -> NSView {
        let view = NSView()
        view.heightAnchor.constraint(equalToConstant: height).isActive = true
        return view
    }

    private func updateSvnStateLabel() {
        let path = pathField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if FileManager.default.isExecutableFile(atPath: path) {
            svnStateLabel.stringValue = "✅ 路径有效，可执行"
        } else {
            svnStateLabel.stringValue = "❌ 找不到可执行文件：\(path)"
        }
    }

    @objc private func detectSvn() {
        pathField.stringValue = AppSettings.detectSvn()
        saveSvnPath()
    }

    @objc private func browseSvn() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.prompt = "选择"
        if panel.runModal() == .OK, let url = panel.url {
            pathField.stringValue = url.path
            saveSvnPath()
        }
    }

    @objc private func saveSvnPath() {
        let path = pathField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        updateSvnStateLabel()
        guard FileManager.default.isExecutableFile(atPath: path) else {
            Dialog.info("svn 不可用", "这个路径不能执行：\(path)")
            return
        }
        var settings = database.loadSettings()
        settings.svnPath = path
        database.saveSettings(settings)
        refreshDiagnostics()
        onChanged()
    }

    @objc private func browseDiffTool() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.prompt = "选择"
        if panel.runModal() == .OK, let url = panel.url {
            diffToolField.stringValue = url.path
            saveSettings()
        }
    }

    @objc private func toggleLaunchAtLogin() {
        let ok = LaunchAtLogin.setEnabled(launchAtLoginBox.state == .on)
        if !ok {
            launchAtLoginBox.state = LaunchAtLogin.isEnabled ? .on : .off
            Dialog.info("开机自启", "无法写入 LaunchAgents 配置。")
        }
    }

    @objc private func saveSettings() {
        var settings = database.loadSettings()
        let path = pathField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if FileManager.default.isExecutableFile(atPath: path) {
            settings.svnPath = path
        }
        settings.promotedActions = promoteItems.filter { $0.1.state == .on }.map { $0.0.rawValue }
        settings.confirmCommands = pathPickItems.filter { $0.1.state == .on }.map { $0.0.rawValue }
        settings.hideProgressOnSuccess = hideProgressBox.state == .on
        settings.showMenuBarItem = showMenuBarBox.state == .on
        settings.hideDockWhenNoWindows = hideDockBox.state == .on
        settings.toolbarUsesSelection = toolbarSelectionBox.state == .on
        settings.showNormalBadge = showNormalBadgeBox.state == .on
        settings.showAdvancedMenuActions = showAdvancedMenuBox.state == .on
        settings.autoCheckUpdates = autoUpdateBox.state == .on
        settings.externalDiffTool = diffToolField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        database.saveSettings(settings)
        updateSvnStateLabel()
        refreshDiagnostics()
        onChanged()
    }

    @objc private func moveToApplications() {
        ExtensionDiagnostics.moveToApplicationsAndRelaunch()
    }

    @objc private func registerExtension() {
        ExtensionDiagnostics.registerFinderSync { [weak self] ok in
            self?.refreshDiagnostics()
            self?.onChanged()
            if ok {
                Dialog.info("扩展已登记", "请确认在「系统设置 → 扩展 → macsvn 扩展」中勾选了访达，然后点击「重启访达」。")
            } else {
                Dialog.info("扩展登记未生效", "请确认应用已放置在 /Applications/macsvn.app 后重试。")
            }
        }
    }

    @objc private func openExtensionSettings() {
        ExtensionDiagnostics.openExtensionSettings()
    }

    @objc private func restartFinder() {
        ExtensionDiagnostics.restartFinder()
    }

    @objc private func recheck() {
        refreshDiagnostics()
        onChanged()
    }

    @objc private func revealLog() {
        ExtensionDiagnostics.revealLogFile()
    }

    @objc private func checkUpdatesNow() {
        UpdateManager.shared.checkForUpdates(manual: true) { [weak self] text in
            self?.updateStatusLabel.stringValue = text
        }
    }

    @objc private func openGitHubRepo() {
        if let url = URL(string: AppVersionInfo.repoURL) {
            NSWorkspace.shared.open(url)
        }
    }
}
