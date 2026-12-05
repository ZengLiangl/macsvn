import AppKit

final class MenuBarController: NSObject, NSMenuDelegate {
    private let database: AppDatabase
    private var statusItem: NSStatusItem?
    private let menu = NSMenu()

    init(database: AppDatabase) {
        self.database = database
        super.init()
        menu.delegate = self
    }

    func setVisible(_ visible: Bool) {
        if visible {
            guard statusItem == nil else { return }
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            item.menu = menu
            statusItem = item
            configureButton()
        } else if let item = statusItem {
            NSStatusBar.system.removeStatusItem(item)
            statusItem = nil
        }
    }

    private func configureButton() {
        guard let button = statusItem?.button else { return }
        if let symbol = NSImage(systemSymbolName: "arrow.triangle.branch", accessibilityDescription: "macsvn") {
            let config = NSImage.SymbolConfiguration(pointSize: 14, weight: .medium)
            let styled = symbol.withSymbolConfiguration(config) ?? symbol
            styled.isTemplate = true
            button.image = styled
        } else {
            button.title = "S"
        }
        button.toolTip = "macsvn 版本控制"
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let copies = database.loadWorkingCopies()
        let status = ExtensionDiagnostics.check(database: database)

        let summaryTitle = copies.isEmpty
            ? "macsvn v\(AppVersionInfo.shortVersion) · 尚未登记工作副本"
            : "macsvn v\(AppVersionInfo.shortVersion) · \(copies.count) 个工作副本"
        let header = NSMenuItem(title: summaryTitle, action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)

        let openMain = NSMenuItem(title: "打开主窗口", action: #selector(openMainWindow), keyEquivalent: "")
        openMain.target = self
        menu.addItem(openMain)

        menu.addItem(.separator())

        let reg = NSMenuItem(title: "登记工作副本…", action: #selector(registerAction), keyEquivalent: "")
        reg.target = self
        menu.addItem(reg)

        let co = NSMenuItem(title: "检出…", action: #selector(checkoutAction), keyEquivalent: "")
        co.target = self
        menu.addItem(co)

        let refresh = NSMenuItem(title: "刷新全部状态", action: #selector(refreshAllAction), keyEquivalent: "")
        refresh.target = self
        refresh.isEnabled = !copies.isEmpty
        menu.addItem(refresh)

        if !copies.isEmpty {
            menu.addItem(.separator())
            let wcMenu = NSMenu()
            for copy in copies {
                let name = URL(fileURLWithPath: copy.path).lastPathComponent
                let item = NSMenuItem(title: name, action: #selector(revealWorkingCopy(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = copy.path
                item.toolTip = copy.path
                wcMenu.addItem(item)
            }
            let wcParent = NSMenuItem(title: "在访达中打开", action: nil, keyEquivalent: "")
            wcParent.submenu = wcMenu
            menu.addItem(wcParent)
        }

        menu.addItem(.separator())

        if status.finderSyncEnabled {
            let ok = NSMenuItem(title: "访达扩展：已启用", action: nil, keyEquivalent: "")
            ok.isEnabled = false
            menu.addItem(ok)
        } else if status.finderSyncRegistered {
            let fix = NSMenuItem(title: "访达扩展：未勾选（点击前往设置）", action: #selector(openExtSettings), keyEquivalent: "")
            fix.target = self
            menu.addItem(fix)
        } else {
            let fix = NSMenuItem(title: "访达扩展：未登记（点击修复）", action: #selector(fixExtensionAction), keyEquivalent: "")
            fix.target = self
            menu.addItem(fix)
        }

        let restart = NSMenuItem(title: "重启访达", action: #selector(restartFinderAction), keyEquivalent: "")
        restart.target = self
        menu.addItem(restart)

        let prefs = NSMenuItem(title: "偏好设置…", action: #selector(openPreferencesAction), keyEquivalent: ",")
        prefs.target = self
        menu.addItem(prefs)

        let update = NSMenuItem(title: "检查更新…", action: #selector(checkUpdatesAction), keyEquivalent: "")
        update.target = self
        menu.addItem(update)

        menu.addItem(.separator())
        let quit = NSMenuItem(title: "退出 macsvn", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quit)
    }

    @objc private func openMainWindow() {
        (NSApp.delegate as? AppDelegate)?.showMainWindow()
    }

    @objc private func registerAction() {
        (NSApp.delegate as? AppDelegate)?.registerWorkingCopy()
    }

    @objc private func checkoutAction() {
        (NSApp.delegate as? AppDelegate)?.checkoutWorkingCopy()
    }

    @objc private func refreshAllAction() {
        (NSApp.delegate as? AppDelegate)?.refreshAllWorkingCopies()
    }

    @objc private func revealWorkingCopy(_ sender: NSMenuItem) {
        guard let path = sender.representedObject as? String else { return }
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }

    @objc private func openExtSettings() {
        ExtensionDiagnostics.openExtensionSettings()
    }

    @objc private func fixExtensionAction() {
        ExtensionDiagnostics.registerFinderSync { _ in
            (NSApp.delegate as? AppDelegate)?.refreshEnvironmentStatus()
        }
    }

    @objc private func restartFinderAction() {
        ExtensionDiagnostics.restartFinder()
    }

    @objc private func openPreferencesAction() {
        (NSApp.delegate as? AppDelegate)?.openPreferences()
    }

    @objc private func checkUpdatesAction() {
        (NSApp.delegate as? AppDelegate)?.checkForUpdates()
    }
}
