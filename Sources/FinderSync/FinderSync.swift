import AppKit
import FinderSync

/// 菜单项 → 命令的映射。
/// Finder 会把扩展返回的菜单复制到自己进程再显示，菜单项的 representedObject
/// 在传递过程中会丢失。tag 是整型，能稳定保留，所以用「自增 tag → 命令」的全局表来还原。
final class MenuInvocationStore {
    static let shared = MenuInvocationStore()
    private var map: [Int: CommandInvocation] = [:]
    private var next = 1

    func put(_ invocation: CommandInvocation) -> Int {
        let tag = next
        next += 1
        map[tag] = invocation
        if map.count > 800 { map.removeAll() }
        return tag
    }

    func get(_ tag: Int) -> CommandInvocation? { map[tag] }
}

fileprivate weak var liveController: FinderSyncController?
fileprivate var retainedControllers: [FinderSyncController] = []

@objc(FinderSync)
final class FinderSyncController: FIFinderSync {
    private let database = AppDatabase(root: SupportPaths.root)
    private var cache = StatusFile()
    private var showNormalBadge = false
    private var known: Set<URL> = []
    private var observerToken: UnsafeMutableRawPointer?

    override init() {
        super.init()
        cache = database.loadStatus()
        showNormalBadge = database.loadSettings().showNormalBadge
        applyRoots()
        installBadges()
        liveController = self
        if retainedControllers.count >= 4 { retainedControllers.removeFirst() }
        retainedControllers.append(self)
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        let token = Unmanaged.passUnretained(self).toOpaque()
        observerToken = token
        CFNotificationCenterAddObserver(
            center,
            token,
            darwinCallback,
            SupportPaths.statusNotification as CFString,
            nil,
            .deliverImmediately
        )
    }

    deinit {
        if let token = observerToken {
            CFNotificationCenterRemoveObserver(
                CFNotificationCenterGetDarwinNotifyCenter(),
                token,
                nil,
                nil
            )
        }
        if liveController === self { liveController = nil }
    }

    override var toolbarItemName: String { "macsvn" }
    override var toolbarItemToolTip: String { "macsvn 版本控制" }
    override var toolbarItemImage: NSImage {
        if let url = Bundle(for: FinderSyncController.self).url(forResource: "AppIcon", withExtension: "icns"),
           let icon = NSImage(contentsOf: url) {
            icon.size = NSSize(width: 18, height: 18)
            return icon
        }
        return badgeImage(text: "S", color: .systemBlue)
    }

    override func menu(for menuKind: FIMenuKind) -> NSMenu {
        cache = database.loadStatus()
        let controller = FIFinderSyncController.default()
        switch menuKind {
        case .contextualMenuForItems:
            return contextMenu(paths: (controller.selectedItemURLs() ?? []).map(\.path))
        case .contextualMenuForContainer:
            if let selected = controller.selectedItemURLs(), !selected.isEmpty {
                return NSMenu()
            }
            return contextMenu(paths: controller.targetedURL().map { [$0.path] } ?? [])
        case .contextualMenuForSidebar:
            return contextMenu(paths: controller.targetedURL().map { [$0.path] } ?? [])
        case .toolbarItemMenu:
            let settings = database.loadSettings()
            if settings.toolbarUsesSelection, let selected = controller.selectedItemURLs(), !selected.isEmpty {
                return contextMenu(paths: selected.map(\.path))
            }
            return contextMenu(paths: controller.targetedURL().map { [$0.path] } ?? [])
        default:
            return NSMenu()
        }
    }

    override func requestBadgeIdentifier(for url: URL) {
        known.insert(url)
        applyBadge(url)
    }

    func reloadFromDisk() {
        cache = database.loadStatus()
        showNormalBadge = database.loadSettings().showNormalBadge
        applyRoots()
        known.forEach(applyBadge)
    }

    private func applyRoots() {
        let roots = database.loadWorkingCopies().map { URL(fileURLWithPath: $0.path) }
        FIFinderSyncController.default().directoryURLs = Set(roots)
    }

    private func applyBadge(_ url: URL) {
        let path = url.path
        if let badge = cache.effectiveBadge(for: path) {
            FIFinderSyncController.default().setBadgeIdentifier(badge.rawValue, for: url)
        } else if showNormalBadge, cache.isScanned(path), url.lastPathComponent != ".DS_Store" {
            FIFinderSyncController.default().setBadgeIdentifier(BadgeKind.normal.rawValue, for: url)
        } else {
            FIFinderSyncController.default().setBadgeIdentifier("", for: url)
        }
    }

    private func installBadges() {
        let items: [(BadgeKind, String, NSColor)] = [
            (.normal, "✓", .systemGreen),
            (.conflict, "!", .systemRed),
            (.missing, "!", .systemOrange),
            (.modified, "M", .systemOrange),
            (.added, "+", .systemTeal),
            (.deleted, "−", .systemGray),
            (.unversioned, "?", .systemBlue),
            (.locked, "K", .systemPurple)
        ]
        for item in items {
            FIFinderSyncController.default().setBadgeImage(
                badgeImage(text: item.1, color: item.2),
                label: item.0.rawValue,
                forBadgeIdentifier: item.0.rawValue
            )
        }
    }

    /// 完整对齐 macSvn 文档的「macsvn 版本控制」右键菜单。
    private func contextMenu(paths: [String]) -> NSMenu {
        let clipboard = database.loadClipboard()
        let flags = MenuPolicy.flags(paths: paths, status: cache, clipboard: clipboard)
        if !flags.inWorkingCopy {
            return outsideMenu(paths: paths)
        }
        let settings = database.loadSettings()
        let menu = NSMenu()
        menu.autoenablesItems = false

        // 可提升到访达一级菜单的 5 个高频操作
        if settings.promotes(.commit) { add(menu, "提交…", .commit, flags.commit, paths) }
        if settings.promotes(.update) { add(menu, "更新", .update, flags.update, paths) }
        if settings.promotes(.diffTwo) || settings.promotes(.diffBase) {
            if let item = compareItem(flags: flags, paths: paths) { menu.addItem(item) }
        }
        if settings.promotes(.paste) { add(menu, "粘贴", .paste, flags.paste, paths) }
        if settings.promotes(.lock) {
            add(menu, "加锁…", .lock, flags.lock, paths)
            add(menu, "解锁", .unlock, flags.unlock, paths)
        }

        let sub = NSMenu()
        sub.autoenablesItems = false
        let showAdvanced = settings.showAdvancedMenuActions

        // 1. 核心同步操作
        add(sub, "提交…", .commit, flags.commit, paths)
        add(sub, "更新", .update, flags.update, paths)
        if showAdvanced {
            add(sub, "更新至指定版本…", .updateToRevision, flags.updateToRevision, paths)
        }
        sub.addItem(.separator())

        // 2. 文件与目录变更
        add(sub, "增加…", .add, flags.add, paths)
        add(sub, "撤销增加", .undoAdd, flags.undoAdd, paths)
        if showAdvanced {
            add(sub, "改名…", .rename, flags.rename, paths)
            add(sub, "创建目录…", .mkdir, flags.mkdir, paths)

            let copyMove = NSMenu()
            copyMove.autoenablesItems = false
            add(copyMove, "复制到剪贴板", .copy, flags.copy, paths)
            add(copyMove, "剪切到剪贴板", .move, flags.move, paths)
            add(copyMove, "粘贴到此目录", .paste, flags.paste, paths)
            addSubmenu(sub, "复制/移动", copyMove)
        }

        let deletion = NSMenu()
        deletion.autoenablesItems = false
        add(deletion, "从版本库删除", .deleteVersioned, flags.deleteVersioned, paths)
        add(deletion, "把未版本化文件移到废纸篓", .trashUnversioned, flags.trashUnversioned, paths)
        addSubmenu(sub, "删除", deletion)

        add(sub, "恢复…", .revert, flags.revert, paths)

        if flags.resolve {
            let resolveMenu = NSMenu()
            resolveMenu.autoenablesItems = false
            add(resolveMenu, "标记为已解决（保留当前内容）", .resolveWorking, true, paths)
            add(resolveMenu, "使用我的版本（mine-full）", .resolveMine, true, paths)
            add(resolveMenu, "使用服务器版本（theirs-full）", .resolveTheirs, true, paths)
            add(resolveMenu, "使用基准版本（base）", .resolveBase, true, paths)
            addSubmenu(sub, "解决冲突", resolveMenu)
        }
        sub.addItem(.separator())

        // 3. 比较、日志与信息
        if let cmp = compareItem(flags: flags, paths: paths) { sub.addItem(cmp) }
        add(sub, "检视修改", .changes, flags.changes, paths)
        add(sub, "显示日志…", .log, flags.log, paths)
        if showAdvanced {
            add(sub, "追溯 (Blame)…", .blame, flags.blame, paths)
            add(sub, "显示信息", .info, flags.info, paths)
        }
        add(sub, "复制 URL", .copyURL, flags.copyURL, paths)
        sub.addItem(.separator())

        if showAdvanced {
            // 4. 属性、忽略与锁定
            add(sub, "属性…", .properties, flags.properties, paths)

            let ignoreMenu = NSMenu()
            ignoreMenu.autoenablesItems = false
            add(ignoreMenu, "忽略该文件名", .ignoreName, flags.ignore, paths)
            add(ignoreMenu, "忽略同类扩展名", .ignoreExt, flags.ignore, paths)
            add(ignoreMenu, "编辑目录忽略规则…", .editIgnore, true, paths)
            addSubmenu(sub, "忽略", ignoreMenu)

            let lockMenu = NSMenu()
            lockMenu.autoenablesItems = false
            add(lockMenu, "加锁…", .lock, flags.lock, paths)
            add(lockMenu, "解锁", .unlock, flags.unlock, paths)
            addSubmenu(sub, "锁定", lockMenu)
            sub.addItem(.separator())

            // 5. 分支、切换、合并与重定位
            add(sub, "切换…", .switchURL, flags.switchURL, paths)
            add(sub, "创建分支 / 标签…", .branch, flags.branch, paths)
            add(sub, "合并…", .merge, flags.merge, paths)
            add(sub, "合并信息…", .mergeinfo, flags.mergeinfo, paths)
            add(sub, "重定位…", .relocate, flags.relocate, paths)
            sub.addItem(.separator())

            // 6. 搁置项、补丁与版本库浏览
            let shelfMenu = NSMenu()
            shelfMenu.autoenablesItems = false
            add(shelfMenu, "搁置当前修改…", .shelve, flags.shelve, paths)
            add(shelfMenu, "管理搁置项…", .manageShelves, flags.manageShelves, paths)
            addSubmenu(sub, "搁置项", shelfMenu)

            let patchMenu = NSMenu()
            patchMenu.autoenablesItems = false
            add(patchMenu, "创建补丁…", .createPatch, flags.createPatch, paths)
            add(patchMenu, "应用补丁…", .applyPatch, flags.applyPatch, paths)
            addSubmenu(sub, "补丁", patchMenu)

            add(sub, "浏览版本库…", .repoBrowser, flags.repoBrowser, paths)
            add(sub, "导出…", .exportWC, flags.exportWC, paths)
        }

        // 7. 常用维护
        add(sub, "清理…", .cleanup, flags.cleanup, paths)
        add(sub, "刷新图标", .refresh, flags.refresh, paths)

        if showAdvanced {
            let otherMenu = NSMenu()
            otherMenu.autoenablesItems = false
            add(otherMenu, "导入目录到版本库…", .importDir, true, paths)
            add(otherMenu, "创建本地版本库…", .createRepo, true, paths)
            add(otherMenu, "升级工作副本…", .upgradeWC, flags.upgradeWC, paths)
            add(otherMenu, "打开 macsvn 主窗口", .open, true, [])
            addSubmenu(sub, "其它", otherMenu)
        }

        let parent = NSMenuItem(title: "macsvn 版本控制", action: nil, keyEquivalent: "")
        parent.submenu = sub
        menu.addItem(parent)
        return menu
    }

    private func compareItem(flags: MenuFlags, paths: [String]) -> NSMenuItem? {
        let diff = NSMenu()
        diff.autoenablesItems = false
        add(diff, "比较两者", .diffTwo, flags.diffTwo, paths)
        add(diff, "与 BASE 版本比较", .diffBase, flags.diffBase, paths)
        let base = database.loadClipboard().compareBase
        if flags.compareWith, let base {
            add(diff, "与「\(URL(fileURLWithPath: base).lastPathComponent)」比较", .compareWith, true, paths)
        }
        add(diff, "稍后比较", .compareLater, flags.compareLater, paths)
        guard diff.items.count > 0 else { return nil }
        let item = NSMenuItem(title: "比较", action: nil, keyEquivalent: "")
        item.submenu = diff
        return item
    }

    private func outsideMenu(paths: [String]) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        add(menu, "打开 macsvn", .open, true, [])
        if paths.count == 1 {
            add(menu, "登记当前目录为工作副本", .register, true, paths)
        }
        add(menu, "检出…", .checkout, true, [])
        add(menu, "浏览版本库…", .repoBrowser, true, [])
        add(menu, "导入此目录到版本库…", .importDir, true, paths)
        add(menu, "创建本地版本库…", .createRepo, true, paths)
        return menu
    }

    private func addSubmenu(_ parent: NSMenu, _ title: String, _ submenu: NSMenu) {
        guard !submenu.items.isEmpty else { return }
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.submenu = submenu
        parent.addItem(item)
    }

    private func add(
        _ menu: NSMenu,
        _ title: String,
        _ action: SvnAction,
        _ enabled: Bool,
        _ paths: [String]
    ) {
        let invocation = CommandInvocation(action: action, paths: paths)
        let item = NSMenuItem(title: title, action: #selector(fire(_:)), keyEquivalent: "")
        item.target = self
        item.tag = MenuInvocationStore.shared.put(invocation)
        item.isEnabled = enabled
        menu.addItem(item)
    }

    @objc func fire(_ sender: NSMenuItem) {
        guard var invocation = MenuInvocationStore.shared.get(sender.tag) else {
            FinderSyncLog.write("点击失败：tag=\(sender.tag) 找不到命令（标题=\(sender.title)）")
            return
        }
        // 修复：直接读取点击时是否按住 Shift，用于临时反转「选择路径」窗口
        invocation.shift = NSEvent.modifierFlags.contains(.shift)
        guard let updated = CommandURLCodec.encode(invocation) else {
            FinderSyncLog.write("点击失败：URL 编码失败 \(invocation.action.rawValue)")
            return
        }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = false
        NSWorkspace.shared.open(updated, configuration: config) { _, error in
            if let error {
                FinderSyncLog.write("点击 \(invocation.action.rawValue) 项数=\(invocation.paths.count) 失败=\(error.localizedDescription)")
            } else {
                FinderSyncLog.write("点击 \(invocation.action.rawValue) 项数=\(invocation.paths.count) shift=\(invocation.shift) 发送=true")
            }
        }
    }

    private func badgeImage(text: String, color: NSColor) -> NSImage {
        let size = NSSize(width: 16, height: 16)
        let image = NSImage(size: size, flipped: false) { rect in
            let circle = rect.insetBy(dx: 0.5, dy: 0.5)
            color.setFill()
            NSBezierPath(ovalIn: circle).fill()
            NSColor.white.withAlphaComponent(0.35).setStroke()
            let ring = NSBezierPath(ovalIn: circle)
            ring.lineWidth = 0.75
            ring.stroke()

            if text == "✓" {
                let check = NSBezierPath()
                check.move(to: NSPoint(x: 4.2, y: 8.2))
                check.line(to: NSPoint(x: 6.9, y: 5.4))
                check.line(to: NSPoint(x: 11.8, y: 10.8))
                check.lineWidth = 2.0
                check.lineCapStyle = .round
                check.lineJoinStyle = .round
                NSColor.white.setStroke()
                check.stroke()
            } else {
                let attributes: [NSAttributedString.Key: Any] = [
                    .font: NSFont.boldSystemFont(ofSize: 9.5),
                    .foregroundColor: NSColor.white
                ]
                let drawing = text as NSString
                let textSize = drawing.size(withAttributes: attributes)
                drawing.draw(
                    at: NSPoint(
                        x: (rect.width - textSize.width) / 2,
                        y: (rect.height - textSize.height) / 2 - 0.3
                    ),
                    withAttributes: attributes
                )
            }
            return true
        }
        image.isTemplate = false
        return image
    }
}

private func darwinCallback(
    _ center: CFNotificationCenter?,
    _ observer: UnsafeMutableRawPointer?,
    _ name: CFNotificationName?,
    _ object: UnsafeRawPointer?,
    _ userInfo: CFDictionary?
) {
    guard observer != nil, let controller = liveController else { return }
    DispatchQueue.main.async { [weak controller] in
        controller?.reloadFromDisk()
    }
}

enum FinderSyncLog {
    static func write(_ line: String) {
        let url = SupportPaths.root.appendingPathComponent("macsvn.log")
        let stamp = ISO8601DateFormatter().string(from: Date())
        let text = "\(stamp) [访达扩展] \(line)\n"
        if let handle = try? FileHandle(forWritingTo: url) {
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: Data(text.utf8))
            try? handle.close()
        } else {
            try? text.write(to: url, atomically: true, encoding: .utf8)
        }
    }
}
