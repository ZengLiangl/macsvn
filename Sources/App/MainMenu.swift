import AppKit

enum MainMenuBuilder {
    static func install(target: AnyObject) {
        let mainMenu = NSMenu()

        // 1. 应用菜单
        let appItem = NSMenuItem()
        let appMenu = NSMenu(title: "macsvn")
        appMenu.addItem(withTitle: "关于 macsvn", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        let checkUpdate = NSMenuItem(title: "检查更新…", action: #selector(AppDelegate.checkForUpdates), keyEquivalent: "")
        checkUpdate.target = target
        appMenu.addItem(checkUpdate)
        appMenu.addItem(.separator())

        let prefs = NSMenuItem(title: "偏好设置…", action: #selector(AppDelegate.openPreferences), keyEquivalent: ",")
        prefs.target = target
        appMenu.addItem(prefs)

        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "隐藏 macsvn", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let hideOthers = NSMenuItem(title: "隐藏其他", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(hideOthers)
        appMenu.addItem(withTitle: "全部显示", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "退出 macsvn", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        mainMenu.addItem(appItem)

        // 2. 文件菜单
        let fileItem = NSMenuItem()
        let fileMenu = NSMenu(title: "文件")
        let registerItem = NSMenuItem(title: "登记工作副本…", action: #selector(AppDelegate.registerWorkingCopy), keyEquivalent: "o")
        registerItem.target = target
        fileMenu.addItem(registerItem)

        let checkoutItem = NSMenuItem(title: "检出…", action: #selector(AppDelegate.checkoutWorkingCopy), keyEquivalent: "n")
        checkoutItem.target = target
        fileMenu.addItem(checkoutItem)

        let browseRepoItem = NSMenuItem(title: "浏览版本库…", action: #selector(AppDelegate.openRepoBrowser), keyEquivalent: "b")
        browseRepoItem.target = target
        fileMenu.addItem(browseRepoItem)

        let importItem = NSMenuItem(title: "导入目录到版本库…", action: #selector(AppDelegate.importDirectory), keyEquivalent: "")
        importItem.target = target
        fileMenu.addItem(importItem)

        let createRepoItem = NSMenuItem(title: "创建本地版本库…", action: #selector(AppDelegate.createLocalRepository), keyEquivalent: "")
        createRepoItem.target = target
        fileMenu.addItem(createRepoItem)

        fileMenu.addItem(.separator())
        let refreshItem = NSMenuItem(title: "刷新全部状态", action: #selector(AppDelegate.refreshAllWorkingCopies), keyEquivalent: "r")
        refreshItem.target = target
        fileMenu.addItem(refreshItem)

        fileMenu.addItem(.separator())
        fileMenu.addItem(withTitle: "关闭窗口", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        fileItem.submenu = fileMenu
        mainMenu.addItem(fileItem)

        // 3. 编辑菜单（补齐文本输入框的复制/粘贴/全选/撤销快捷键）
        let editItem = NSMenuItem()
        let editMenu = NSMenu(title: "编辑")
        editMenu.addItem(withTitle: "撤销", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = NSMenuItem(title: "重做", action: Selector(("redo:")), keyEquivalent: "Z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(redo)
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "复制", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = editMenu
        mainMenu.addItem(editItem)

        // 4. 窗口菜单
        let windowItem = NSMenuItem()
        let windowMenu = NSMenu(title: "窗口")
        let showMain = NSMenuItem(title: "显示主窗口", action: #selector(AppDelegate.showMainWindow), keyEquivalent: "1")
        showMain.target = target
        windowMenu.addItem(showMain)
        windowMenu.addItem(.separator())
        windowMenu.addItem(withTitle: "最小化", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: "缩放", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        windowMenu.addItem(.separator())
        windowMenu.addItem(withTitle: "前置全部窗口", action: #selector(NSApplication.arrangeInFront(_:)), keyEquivalent: "")
        windowItem.submenu = windowMenu
        mainMenu.addItem(windowItem)

        // 5. 帮助菜单
        let helpItem = NSMenuItem()
        let helpMenu = NSMenu(title: "帮助")
        let extSettings = NSMenuItem(title: "打开访达扩展设置…", action: #selector(AppDelegate.openFinderExtensionSettings), keyEquivalent: "")
        extSettings.target = target
        helpMenu.addItem(extSettings)

        let restartFinder = NSMenuItem(title: "重启访达", action: #selector(AppDelegate.restartFinderAction), keyEquivalent: "")
        restartFinder.target = target
        helpMenu.addItem(restartFinder)

        helpMenu.addItem(.separator())
        let revealLog = NSMenuItem(title: "在访达中显示运行日志", action: #selector(AppDelegate.revealLogFile), keyEquivalent: "")
        revealLog.target = target
        helpMenu.addItem(revealLog)

        helpItem.submenu = helpMenu
        mainMenu.addItem(helpItem)

        NSApp.mainMenu = mainMenu
        NSApp.windowsMenu = windowMenu
        NSApp.helpMenu = helpMenu
    }
}
