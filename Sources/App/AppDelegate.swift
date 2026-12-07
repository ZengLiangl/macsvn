import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var database: AppDatabase!
    private var monitor: StatusMonitor!
    private var main: MainWindowController!
    private var menuBar: MenuBarController!
    private var preferences: PreferencesWindowController?
    private var launchedByURL = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        database = AppDatabase(root: SupportPaths.root)
        monitor = StatusMonitor(database: database)
        main = MainWindowController(database: database)
        menuBar = MenuBarController(database: database)
        menuBar.setVisible(database.loadSettings().showMenuBarItem)
        MainMenuBuilder.install(target: self)

        CommandCenter.shared.configure(database: database, monitor: monitor, main: main)
        monitor.onStatus = { [weak main] text in
            main?.setStatus(text)
            main?.reload()
        }
        monitor.start()

        let launchInBackground = CommandLine.arguments.contains("--background")
        let settings = database.loadSettings()
        if NSAppleEventManager.shared().currentAppleEvent?.eventID == AEEventID(kAEGetURL) {
            launchedByURL = true
        }
        if settings.hideDockWhenNoWindows {
            NSApp.setActivationPolicy(.accessory)
        } else {
            NSApp.setActivationPolicy(.regular)
        }

        if !launchInBackground && !launchedByURL {
            // 等待 0.25s 确认是否由访达右键的 macsvn:// URL 唤起（GURL 事件常晚于 DidFinishLaunching 几十毫秒到达）。
            // 若是由访达右键触发，全程静默执行对应命令，绝不弹出主面板。
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                guard let self else { return }
                if self.launchedByURL {
                    self.updateDockVisibility()
                } else {
                    self.showMainWindow()
                }
            }
        }
        main.refreshEnvironmentBanner()

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleWindowWillClose),
            name: NSWindow.willCloseNotification,
            object: nil
        )

        if settings.autoCheckUpdates {
            DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) {
                UpdateManager.shared.checkForUpdates(manual: false)
            }
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        launchedByURL = true
        urls.forEach { CommandCenter.shared.accept(url: $0) }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            showMainWindow()
        }
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        // 关闭主窗口后继续在菜单栏常驻，保持访达角标同步与右键命令响应
        false
    }

    @objc func showMainWindow() {
        ensureDockVisible()
        main.showWindow(nil)
        main.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        main.refreshEnvironmentBanner()
    }

    @objc func openPreferences() {
        ensureDockVisible()
        if preferences == nil {
            preferences = PreferencesWindowController(database: database) { [weak self] in
                guard let self else { return }
                self.menuBar.setVisible(self.database.loadSettings().showMenuBarItem)
                self.updateDockVisibility()
                self.main.reload()
                self.main.refreshEnvironmentBanner()
            }
        }
        preferences?.reload()
        preferences?.showWindow(nil)
        preferences?.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func ensureDockVisible() {
        if NSApp.activationPolicy() != .regular {
            NSApp.setActivationPolicy(.regular)
        }
    }

    func updateDockVisibility(excluding closingWindow: NSWindow? = nil) {
        let shouldHide = database.loadSettings().hideDockWhenNoWindows
        if !shouldHide {
            ensureDockVisible()
            return
        }
        let hasVisibleWindow = NSApp.windows.contains { win in
            win !== closingWindow && win.isVisible && win.canBecomeMain && win.level == .normal
        }
        if !hasVisibleWindow {
            if NSApp.activationPolicy() != .accessory {
                let ok = NSApp.setActivationPolicy(.accessory)
                NSApp.hide(nil)
                AppLog.write("隐藏 Dock 图标 -> accessory (ok=\(ok))")
            }
        }
    }

    @objc private func handleWindowWillClose(_ notification: Notification) {
        let closing = notification.object as? NSWindow
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            self?.updateDockVisibility(excluding: closing)
        }
    }

    @objc func registerWorkingCopy() {
        CommandCenter.shared.register(paths: [])
    }

    @objc func checkoutWorkingCopy() {
        CommandCenter.shared.perform(CommandInvocation(action: .checkout, paths: []))
    }

    @objc func openRepoBrowser() {
        CommandCenter.shared.perform(CommandInvocation(action: .repoBrowser, paths: []))
    }

    @objc func importDirectory() {
        CommandCenter.shared.perform(CommandInvocation(action: .importDir, paths: []))
    }

    @objc func createLocalRepository() {
        CommandCenter.shared.perform(CommandInvocation(action: .createRepo, paths: []))
    }

    @objc func refreshAllWorkingCopies() {
        CommandCenter.shared.perform(CommandInvocation(action: .refresh, paths: []))
    }

    @objc func openFinderExtensionSettings() {
        ExtensionDiagnostics.openExtensionSettings()
    }

    @objc func restartFinderAction() {
        ExtensionDiagnostics.restartFinder()
        main.setStatus("已重启访达")
    }

    @objc func revealLogFile() {
        ExtensionDiagnostics.revealLogFile()
    }

    @objc func checkForUpdates() {
        UpdateManager.shared.checkForUpdates(manual: true)
    }

    func refreshEnvironmentStatus() {
        main.refreshEnvironmentBanner()
        preferences?.refreshDiagnostics()
    }
}
