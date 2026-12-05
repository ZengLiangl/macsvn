import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var database: AppDatabase!
    private var monitor: StatusMonitor!
    private var main: MainWindowController!
    private var menuBar: MenuBarController!
    private var preferences: PreferencesWindowController?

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
        if !launchInBackground {
            showMainWindow()
        }
        main.refreshEnvironmentBanner()

        if database.loadSettings().autoCheckUpdates {
            DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) {
                UpdateManager.shared.checkForUpdates(manual: false)
            }
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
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
        main.showWindow(nil)
        main.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        main.refreshEnvironmentBanner()
    }

    @objc func openPreferences() {
        if preferences == nil {
            preferences = PreferencesWindowController(database: database) { [weak self] in
                guard let self else { return }
                self.menuBar.setVisible(self.database.loadSettings().showMenuBarItem)
                self.main.reload()
                self.main.refreshEnvironmentBanner()
            }
        }
        preferences?.reload()
        preferences?.showWindow(nil)
        preferences?.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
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
