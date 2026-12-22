import AppKit

final class CommandCenter: NSObject, NSWindowDelegate {
    static let shared = CommandCenter()

    private var database: AppDatabase?
    private(set) var monitor: StatusMonitor?
    private weak var main: MainWindowController?
    private var windows: [NSWindowController] = []
    private var busy: Set<String> = []
    private var ready = false
    private var pending: [CommandInvocation] = []

    func configure(database: AppDatabase, monitor: StatusMonitor, main: MainWindowController) {
        self.database = database
        self.monitor = monitor
        self.main = main
        ready = true
        let queued = pending
        pending.removeAll()
        queued.forEach(perform)
    }

    func accept(url: URL) {
        guard let invocation = CommandURLCodec.decode(url) else { return }
        if ready {
            perform(invocation)
        } else {
            pending.append(invocation)
        }
    }

    func perform(_ invocation: CommandInvocation) {
        if !Thread.isMainThread {
            DispatchQueue.main.async { self.perform(invocation) }
            return
        }
        switch invocation.action {
        case .open:
            main?.showWindow(nil)
            NSApp.activate(ignoringOtherApps: true)
        case .register:
            register(paths: invocation.paths)
        case .checkout:
            showCheckout()
        case .createRepo:
            showCreateRepo(initialPath: invocation.paths.first ?? "")
        case .importDir:
            showImport(localPath: invocation.paths.first)
        case .repoBrowser:
            if let path = invocation.paths.first, let copy = database?.workingCopy(containing: path) {
                showRepoBrowser(initialURL: URLDisplay.decode(copy.url), cwd: URL(fileURLWithPath: copy.path))
            } else if let url = Dialog.ask("浏览版本库", "输入远程或本地版本库 URL：", value: "", placeholder: "https://svn.example.com/repo") {
                if !url.isEmpty {
                    showRepoBrowser(initialURL: URLDisplay.decode(url), cwd: FileManager.default.homeDirectoryForCurrentUser)
                }
            }
        case .refresh:
            refresh(invocation.paths)
        case .copyURL:
            copyURL(invocation.paths)
        default:
            guard let path = invocation.paths.first, let database else { return }
            guard let copy = database.workingCopy(containing: path) else {
                Dialog.info("未登记", "这个路径不在已登记的工作副本里。")
                return
            }
            deliver(invocation, root: URL(fileURLWithPath: copy.path), copy: copy)
        }
    }

    func register(paths: [String]) {
        let chosen: String?
        if let first = paths.first {
            chosen = first
        } else {
            let panel = NSOpenPanel()
            panel.canChooseDirectories = true
            panel.canChooseFiles = false
            panel.prompt = "登记"
            chosen = panel.runModal() == .OK ? panel.url?.path : nil
        }
        guard let chosen else { return }
        if PathID.isCloudMirror(chosen) {
            Dialog.info("云盘目录", "访达扩展可能不会在这个目录显示菜单。主窗口里仍然可以操作。")
        }
        let cwd = URL(fileURLWithPath: chosen)
        launch(title: "登记", actionArgs: SvnCommands.info([chosen]), cwd: cwd, write: false, password: nil, username: nil, trust: false, promptsLeft: 2, quiet: true) { [weak self] result in
            guard let self, let database = self.database else { return }
            guard result.code == 0, let info = SvnXML.parseInfo(result.stdoutText) else {
                Dialog.info("不是工作副本", result.combinedText.isEmpty ? "svn info 失败。" : result.combinedText)
                return
            }
            let root = info.wcRoot.isEmpty ? chosen : info.wcRoot
            database.upsert(WorkingCopy(path: root, url: info.url, revision: info.revision, repositoryRoot: info.repositoryRoot))
            self.monitor?.rewatch()
            self.monitor?.scan(root: root)
            self.main?.reload()
            self.main?.refreshEnvironmentBanner()
            self.main?.setStatus("已登记 \(root)")
        }
    }

    private func deliver(_ invocation: CommandInvocation, root: URL, copy: WorkingCopy) {
        let paths = invocation.paths.map(PathID.normalize)
        switch invocation.action {
        case .update:
            withPaths(invocation, paths) { [weak self] chosen in
                self?.runUpdate(paths: chosen, revision: nil, cwd: root)
            }
        case .updateToRevision:
            guard let revision = Dialog.ask("更新至指定版本", "填写修订版本号，或 {日期}（留空或 HEAD 表示最新）。", value: "HEAD") else { return }
            guard revision.isEmpty || revision == "HEAD" || RevisionInput.isValid(revision) else {
                Dialog.info("修订版本无效", "只接受数字或 {日期}。")
                return
            }
            let value = (revision.isEmpty || revision == "HEAD") ? nil : revision
            runUpdate(paths: paths, revision: value, cwd: root)
        case .commit:
            prepareCommit(paths: paths, cwd: root)
        case .add:
            withPaths(invocation, paths) { [weak self] chosen in
                self?.launch(title: "增加", actionArgs: SvnCommands.add(chosen, depth: "infinity"), cwd: root, write: true, password: nil, username: nil, trust: false, promptsLeft: 2) { _ in
                    self?.monitor?.scan(root: root.path)
                }
            }
        case .undoAdd, .revert:
            withPaths(invocation, paths) { [weak self] chosen in
                let recursive = chosen.contains { self?.isDirectory($0) == true }
                self?.launch(title: "恢复", actionArgs: SvnCommands.revert(chosen, recursive: recursive), cwd: root, write: true, password: nil, username: nil, trust: false, promptsLeft: 2) { _ in
                    self?.monitor?.scan(root: root.path)
                }
            }
        case .deleteVersioned:
            withPaths(invocation, paths) { [weak self] chosen in
                self?.launch(title: "删除", actionArgs: SvnCommands.delete(chosen), cwd: root, write: true, password: nil, username: nil, trust: false, promptsLeft: 2) { _ in
                    self?.monitor?.scan(root: root.path)
                }
            }
        case .rename:
            renameItem(paths[0], root: root)
        case .mkdir:
            createDirectory(in: paths[0], root: root)
        case .copy, .move:
            guard let database else { return }
            var clip = database.loadClipboard()
            clip.paths = paths
            clip.isMove = invocation.action == .move
            database.saveClipboard(clip)
            let verb = invocation.action == .move ? "剪切" : "复制"
            main?.setStatus("已\(verb) \(paths.count) 项，选中目标文件夹后执行「粘贴」")
        case .paste:
            paste(paths: paths, root: root)
        case .lock:
            withPaths(invocation, paths) { [weak self] chosen in
                guard !chosen.isEmpty else { return }
                let msg = Dialog.ask("加锁", "可选：填写加锁说明（留空直接加锁）。", value: "")
                guard msg != nil else { return }
                self?.launch(title: "加锁", actionArgs: SvnCommands.lock(chosen, message: msg), cwd: root, write: true, password: nil, username: nil, trust: false, promptsLeft: 2) { _ in
                    self?.monitor?.scan(root: root.path)
                }
            }
        case .unlock:
            launch(title: "解锁", actionArgs: SvnCommands.unlock(paths), cwd: root, write: true, password: nil, username: nil, trust: false, promptsLeft: 2) { [weak self] _ in
                self?.monitor?.scan(root: root.path)
            }
        case .resolveWorking:
            resolveConflict(paths, accept: "working", root: root)
        case .resolveMine:
            resolveConflict(paths, accept: "mine-full", root: root)
        case .resolveTheirs:
            resolveConflict(paths, accept: "theirs-full", root: root)
        case .resolveBase:
            resolveConflict(paths, accept: "base", root: root)
        case .ignoreName:
            addIgnore(paths: paths, byExtension: false, root: root)
        case .ignoreExt:
            addIgnore(paths: paths, byExtension: true, root: root)
        case .editIgnore:
            let dir = isDirectory(paths[0]) ? paths[0] : URL(fileURLWithPath: paths[0]).deletingLastPathComponent().path
            showProperties(path: dir, root: root)
        case .properties:
            showProperties(path: paths[0], root: root)
        case .switchURL:
            showSwitch(path: paths[0], root: root, fallbackURL: copy.url)
        case .branch:
            showBranch(path: paths[0], root: root, copy: copy)
        case .merge:
            showMerge(targetPath: paths[0], root: root, defaultURL: copy.url)
        case .mergeinfo:
            showMergeInfo(targetPath: paths[0], root: root, defaultURL: copy.url)
        case .relocate:
            showRelocate(root: root, copy: copy)
        case .exportWC:
            exportSource(paths[0], revision: nil, cwd: root)
        case .shelve:
            shelveChanges(paths: paths, root: root)
        case .manageShelves:
            showShelves(root: root)
        case .createPatch:
            createPatch(paths: paths, root: root)
        case .applyPatch:
            let targetDir = isDirectory(paths[0]) ? paths[0] : root.path
            applyPatch(targetDir: targetDir, root: root)
        case .blame:
            showBlame(path: paths[0], cwd: root)
        case .upgradeWC:
            if Dialog.confirm("升级工作副本", "将对「\(root.lastPathComponent)」执行 svn upgrade，升级后旧版 svn 客户端将无法读写该工作副本。确定继续？", ok: "升级") {
                launch(title: "升级工作副本", actionArgs: SvnCommands.upgrade(root.path), cwd: root, write: true, password: nil, username: nil, trust: false, promptsLeft: 1) { [weak self] _ in
                    self?.monitor?.scan(root: root.path)
                }
            }
        case .compareLater:
            guard let database, let path = paths.first else { return }
            var clip = database.loadClipboard()
            clip.compareBase = PathID.normalize(path)
            database.saveClipboard(clip)
            main?.setStatus("已记下「\(URL(fileURLWithPath: path).lastPathComponent)」，再选另一个文件即可比较")
        case .compareWith:
            guard let database,
                  let base = database.loadClipboard().compareBase,
                  let path = paths.first else {
                Dialog.info("比较", "先用「稍后比较」记下一个文件。")
                return
            }
            showTwoDiff(base, path, cwd: root)
        case .trashUnversioned:
            for path in paths {
                try? FileManager.default.trashItem(at: URL(fileURLWithPath: path), resultingItemURL: nil)
            }
            monitor?.scan(root: root.path)
        case .diffBase:
            showBaseDiff(paths[0], cwd: root)
        case .diffTwo:
            guard paths.count >= 2 else { return }
            showTwoDiff(paths[0], paths[1], cwd: root)
        case .info:
            launch(title: "信息", actionArgs: SvnCommands.info([paths[0]]), cwd: root, write: false, password: nil, username: nil, trust: false, promptsLeft: 2, quiet: true) { [weak self] result in
                guard result.code == 0, let info = SvnXML.parseInfo(result.stdoutText) else {
                    Dialog.info("信息", result.combinedText)
                    return
                }
                let text = [
                    "路径: \(paths[0])",
                    "URL: \(URLDisplay.decode(info.url))",
                    "相对 URL: \(URLDisplay.decode(info.relativeURL))",
                    "版本库根: \(URLDisplay.decode(info.repositoryRoot))",
                    "修订版本: r\(info.revision)",
                    "调度: \(info.schedule)",
                    "深度: \(info.depth)",
                    "工作副本根: \(info.wcRoot)"
                ].joined(separator: "\n")
                self?.show(TextWindow(title: "信息 — \(URL(fileURLWithPath: paths[0]).lastPathComponent)", text: text))
            }
        case .changes:
            showChanges(root)
        case .log:
            showLog(paths[0], cwd: root)
        case .cleanup:
            guard let options = Dialog.cleanupOptions() else { return }
            if options.unversioned || options.ignored {
                guard Dialog.confirm("确认删除文件", "你勾选了删除未版本化或被忽略文件，此操作不可撤销。确定继续清理？", ok: "继续清理") else { return }
            }
            launch(title: "清理", actionArgs: SvnCommands.cleanup(root.path, unversioned: options.unversioned, ignored: options.ignored), cwd: root, write: true, password: nil, username: nil, trust: false, promptsLeft: 2) { [weak self] _ in
                self?.monitor?.scan(root: root.path)
            }
        default:
            break
        }
    }

    // MARK: - 文件操作 / 冲突 / 忽略 / 属性

    private func renameItem(_ path: String, root: URL) {
        let url = URL(fileURLWithPath: path)
        let oldName = url.lastPathComponent
        guard let newName = Dialog.ask("改名", "输入「\(oldName)」的新名称：", value: oldName),
              !newName.isEmpty, newName != oldName else { return }
        guard !newName.contains("/") else {
            Dialog.info("名称无效", "文件名不能包含斜杠「/」。")
            return
        }
        let target = url.deletingLastPathComponent().appendingPathComponent(newName).path
        launch(title: "改名", actionArgs: SvnCommands.move([path], to: target), cwd: root, write: true, password: nil, username: nil, trust: false, promptsLeft: 2) { [weak self] _ in
            self?.monitor?.scan(root: root.path)
        }
    }

    private func createDirectory(in path: String, root: URL) {
        let baseDir = isDirectory(path) ? path : URL(fileURLWithPath: path).deletingLastPathComponent().path
        guard let name = Dialog.ask("创建版本化目录", "将在 \(URL(fileURLWithPath: baseDir).lastPathComponent) 下创建目录并纳入 SVN：", value: "", placeholder: "新目录名"),
              !name.isEmpty else { return }
        let target = URL(fileURLWithPath: baseDir).appendingPathComponent(name).path
        launch(title: "创建目录", actionArgs: SvnCommands.mkdir(target), cwd: root, write: true, password: nil, username: nil, trust: false, promptsLeft: 2) { [weak self] _ in
            self?.monitor?.scan(root: root.path)
        }
    }

    private func resolveConflict(_ paths: [String], accept: String, root: URL) {
        launch(title: "解决冲突", actionArgs: SvnCommands.resolve(paths, accept: accept), cwd: root, write: true, password: nil, username: nil, trust: false, promptsLeft: 1) { [weak self] _ in
            self?.monitor?.scan(root: root.path)
        }
    }

    private func addIgnore(paths: [String], byExtension: Bool, root: URL) {
        guard let first = paths.first else { return }
        let parentDir = URL(fileURLWithPath: first).deletingLastPathComponent().path
        var patterns: [String] = []
        for p in paths {
            let url = URL(fileURLWithPath: p)
            if byExtension {
                let ext = url.pathExtension
                if !ext.isEmpty { patterns.append("*.\(ext)") }
            } else {
                patterns.append(url.lastPathComponent)
            }
        }
        guard !patterns.isEmpty else {
            Dialog.info("忽略", "所选文件没有扩展名，无法按扩展名忽略。")
            return
        }
        launch(title: "读取忽略规则", actionArgs: SvnCommands.propget("svn:ignore", path: parentDir), cwd: root, write: false, password: nil, username: nil, trust: false, promptsLeft: 1, quiet: true) { [weak self] res in
            guard let self else { return }
            var existing = res.stdoutText
                .split(whereSeparator: \.isNewline)
                .map { String($0).trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            for pat in patterns where !existing.contains(pat) {
                existing.append(pat)
            }
            let newValue = existing.joined(separator: "\n") + "\n"
            self.launch(title: "更新忽略规则", actionArgs: SvnCommands.propset("svn:ignore", value: newValue, path: parentDir), cwd: root, write: true, password: nil, username: nil, trust: false, promptsLeft: 1) { _ in
                self.monitor?.scan(root: root.path)
                self.main?.setStatus("已将 \(patterns.joined(separator: ", ")) 加入忽略列表")
            }
        }
    }

    private func showProperties(path: String, root: URL) {
        func fetchProps(_ done: @escaping ([SvnPropertyEntry]) -> Void) {
            launch(title: "读取属性", actionArgs: SvnCommands.proplist(path), cwd: root, write: false, password: nil, username: nil, trust: false, promptsLeft: 1, quiet: true) { res in
                done(res.code == 0 ? SvnXML.parseProperties(res.stdoutText) : [])
            }
        }
        fetchProps { [weak self] entries in
            guard let self else { return }
            let handlers = PropertiesWindow.Handlers(
                onSet: { [weak self] name, value, recursive, done in
                    self?.launch(title: "设置属性", actionArgs: SvnCommands.propset(name, value: value, path: path, recursive: recursive), cwd: root, write: true, password: nil, username: nil, trust: false, promptsLeft: 1) { _ in
                        self?.monitor?.scan(root: root.path)
                        fetchProps(done)
                    }
                },
                onDelete: { [weak self] name, recursive, done in
                    self?.launch(title: "删除属性", actionArgs: SvnCommands.propdel(name, path: path, recursive: recursive), cwd: root, write: true, password: nil, username: nil, trust: false, promptsLeft: 1) { _ in
                        self?.monitor?.scan(root: root.path)
                        fetchProps(done)
                    }
                },
                onRefresh: { done in fetchProps(done) }
            )
            self.show(PropertiesWindow(targetPath: path, entries: entries, handlers: handlers))
        }
    }

    // MARK: - 分支 / 切换 / 合并 / 重定位

    private func showBranch(path: String, root: URL, copy: WorkingCopy) {
        launch(title: "读取信息", actionArgs: SvnCommands.info([path]), cwd: root, write: false, password: nil, username: nil, trust: false, promptsLeft: 2, quiet: true) { [weak self] res in
            guard let self else { return }
            let sourceURL = URLDisplay.decode(SvnXML.parseInfo(res.stdoutText)?.url ?? copy.url)
            let repoRoot = URLDisplay.decode(SvnXML.parseInfo(res.stdoutText)?.repositoryRoot ?? copy.repositoryRoot)
            let win = BranchTagWindow(sourceURL: sourceURL, repoRoot: repoRoot) { [weak self] targetURL, message, switchAfter in
                guard let self else { return }
                self.launch(title: "创建分支", actionArgs: SvnCommands.copyURL(from: sourceURL, to: targetURL, message: message), cwd: root, write: true, password: nil, username: nil, trust: false, promptsLeft: 2) { res in
                    guard res.code == 0 else { return }
                    self.main?.setStatus("已创建分支：\(targetURL)")
                    if switchAfter {
                        self.launch(title: "切换分支", actionArgs: SvnCommands.switchURL(targetURL, path: path), cwd: root, write: true, password: nil, username: nil, trust: false, promptsLeft: 2) { swRes in
                            if swRes.code == 0 {
                                self.refreshWorkingCopyInfo(root: root)
                            }
                        }
                    }
                }
            }
            self.show(win)
        }
    }

    private func showSwitch(path: String, root: URL, fallbackURL: String) {
        launch(title: "读取信息", actionArgs: SvnCommands.info([path]), cwd: root, write: false, password: nil, username: nil, trust: false, promptsLeft: 2, quiet: true) { [weak self] res in
            guard let self else { return }
            let currentURL = URLDisplay.decode(SvnXML.parseInfo(res.stdoutText)?.url ?? fallbackURL)
            let win = SwitchWindow(currentURL: currentURL) { [weak self] targetURL, revision in
                guard let self else { return }
                self.launch(title: "切换", actionArgs: SvnCommands.switchURL(targetURL, path: path, revision: revision.isEmpty ? nil : revision), cwd: root, write: true, password: nil, username: nil, trust: false, promptsLeft: 2) { swRes in
                    if swRes.code == 0 {
                        self.refreshWorkingCopyInfo(root: root)
                    }
                }
            }
            self.show(win)
        }
    }

    private func showMerge(targetPath: String, root: URL, defaultURL: String) {
        let win = MergeWindow(defaultURL: URLDisplay.decode(defaultURL)) { [weak self] sourceURL, range, dryRun in
            guard let self else { return }
            self.launch(title: dryRun ? "预演合并" : "合并", actionArgs: SvnCommands.merge(sourceURL: sourceURL, targetPath: targetPath, revisionRange: range, dryRun: dryRun), cwd: root, write: !dryRun, password: nil, username: nil, trust: false, promptsLeft: 2, quiet: dryRun) { res in
                if dryRun {
                    let output = res.combinedText.isEmpty ? "没有可合并的改动。" : res.combinedText
                    self.show(TextWindow(title: "预演合并结果（未修改工作副本）", text: output))
                } else {
                    self.monitor?.scan(root: root.path)
                }
            }
        }
        show(win)
    }

    private func showMergeInfo(targetPath: String, root: URL, defaultURL: String) {
        guard let sourceURL = Dialog.ask("合并信息", "输入要对比的源分支 URL：", value: URLDisplay.decode(defaultURL)), !sourceURL.isEmpty else { return }
        launch(title: "待合并修订", actionArgs: SvnCommands.mergeinfo(sourceURL: sourceURL, targetPath: targetPath, showRevs: "eligible"), cwd: root, write: false, password: nil, username: nil, trust: false, promptsLeft: 2, quiet: true) { [weak self] eligible in
            guard let self else { return }
            self.launch(title: "已合并修订", actionArgs: SvnCommands.mergeinfo(sourceURL: sourceURL, targetPath: targetPath, showRevs: "merged"), cwd: root, write: false, password: nil, username: nil, trust: false, promptsLeft: 1, quiet: true) { merged in
                let text = """
                源分支：\(sourceURL)
                目标路径：\(targetPath)

                === 待合并（Eligible）===
                \(eligible.stdoutText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "（无）" : eligible.stdoutText.trimmingCharacters(in: .whitespacesAndNewlines))

                === 已合并（Merged）===
                \(merged.stdoutText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "（无）" : merged.stdoutText.trimmingCharacters(in: .whitespacesAndNewlines))
                """
                self.show(TextWindow(title: "合并信息", text: text))
            }
        }
    }

    private func showRelocate(root: URL, copy: WorkingCopy) {
        let oldRoot = URLDisplay.decode(copy.repositoryRoot.isEmpty ? copy.url : copy.repositoryRoot)
        let win = RelocateWindow(oldRootURL: oldRoot) { [weak self] newRoot in
            guard let self else { return }
            self.launch(title: "重定位", actionArgs: SvnCommands.relocate(from: oldRoot, to: newRoot, path: root.path), cwd: root, write: true, password: nil, username: nil, trust: false, promptsLeft: 2) { res in
                if res.code == 0 {
                    self.refreshWorkingCopyInfo(root: root)
                }
            }
        }
        show(win)
    }

    private func refreshWorkingCopyInfo(root: URL) {
        launch(title: "同步工作副本信息", actionArgs: SvnCommands.info([root.path]), cwd: root, write: false, password: nil, username: nil, trust: false, promptsLeft: 1, quiet: true) { [weak self] res in
            guard let self, res.code == 0, let info = SvnXML.parseInfo(res.stdoutText) else { return }
            if var wc = self.database?.workingCopy(containing: root.path) {
                wc.url = info.url
                wc.revision = info.revision
                wc.repositoryRoot = info.repositoryRoot
                self.database?.upsert(wc)
            }
            self.monitor?.scan(root: root.path)
            self.main?.reload()
        }
    }

    // MARK: - 版本库浏览器 / 导出 / 导入 / 本地建库

    private func showRepoBrowser(initialURL: String, cwd: URL) {
        let handlers = RepoBrowserWindow.Handlers(
            onList: { [weak self] url, rev, done in
                self?.launch(title: "浏览版本库", actionArgs: SvnCommands.list(url, revision: rev), cwd: cwd, write: false, password: nil, username: nil, trust: false, promptsLeft: 2, quiet: true) { res in
                    if res.code == 0 {
                        done(SvnXML.parseList(res.stdoutText))
                    } else {
                        Dialog.info("无法列出目录", res.combinedText)
                        done([])
                    }
                }
            },
            onCat: { [weak self] url, rev in
                self?.launch(title: "查看文件", actionArgs: SvnCommands.cat(url, revision: rev), cwd: cwd, write: false, password: nil, username: nil, trust: false, promptsLeft: 2, quiet: true) { res in
                    guard res.code == 0 else { Dialog.info("读取失败", res.combinedText); return }
                    if res.stdout.prefix(8000).contains(0) {
                        Dialog.info("二进制文件", "该文件为二进制内容，建议使用「导出…」下载到本地查看。")
                        return
                    }
                    let name = URL(string: url)?.lastPathComponent ?? url
                    self?.show(TextWindow(title: name, text: res.stdoutText))
                }
            },
            onCheckout: { [weak self] url in
                self?.showCheckout(initialURL: url)
            },
            onExport: { [weak self] url, rev in
                self?.exportSource(url, revision: rev.isEmpty ? nil : rev, cwd: cwd)
            },
            onMkdir: { [weak self] parentURL, done in
                guard let name = Dialog.ask("在版本库新建目录", "输入新目录名：", value: ""), !name.isEmpty else { return }
                guard let msg = Dialog.ask("提交说明", "输入创建目录的提交说明：", value: "Create directory \(name)"), !msg.isEmpty else { return }
                let target = "\(parentURL)/\(name)"
                self?.launch(title: "新建远程目录", actionArgs: SvnCommands.mkdirURL([target], message: msg), cwd: cwd, write: false, password: nil, username: nil, trust: false, promptsLeft: 2) { res in
                    if res.code == 0 { done() }
                }
            },
            onRename: { [weak self] itemURL, done in
                let oldName = URL(string: itemURL)?.lastPathComponent ?? ""
                guard let newName = Dialog.ask("远程改名", "输入「\(oldName)」的新名称：", value: oldName), !newName.isEmpty, newName != oldName else { return }
                guard let msg = Dialog.ask("提交说明", "输入改名的提交说明：", value: "Rename \(oldName) to \(newName)"), !msg.isEmpty else { return }
                guard let parent = URL(string: itemURL)?.deletingLastPathComponent().absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/")) else { return }
                self?.launch(title: "远程改名", actionArgs: SvnCommands.moveURL(from: itemURL, to: "\(parent)/\(newName)", message: msg), cwd: cwd, write: false, password: nil, username: nil, trust: false, promptsLeft: 2) { res in
                    if res.code == 0 { done() }
                }
            },
            onDelete: { [weak self] itemURL, done in
                guard Dialog.confirm("从版本库删除", "确定直接从远程版本库删除以下项目？\n\(itemURL)", ok: "删除") else { return }
                guard let msg = Dialog.ask("提交说明", "输入删除的提交说明：", value: "Delete item"), !msg.isEmpty else { return }
                self?.launch(title: "远程删除", actionArgs: SvnCommands.deleteURL(itemURL, message: msg), cwd: cwd, write: false, password: nil, username: nil, trust: false, promptsLeft: 2) { res in
                    if res.code == 0 { done() }
                }
            }
        )
        show(RepoBrowserWindow(initialURL: initialURL, handlers: handlers))
    }

    private func exportSource(_ source: String, revision: String?, cwd: URL) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "导出到此处"
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let destDir = panel.url else { return }
        let name = URL(fileURLWithPath: source).lastPathComponent
        let dest = destDir.appendingPathComponent(name.isEmpty ? "export" : name).path
        launch(title: "导出", actionArgs: SvnCommands.export(source: source, destination: dest, revision: revision), cwd: cwd, write: false, password: nil, username: nil, trust: false, promptsLeft: 2) { [weak self] res in
            if res.code == 0 {
                self?.main?.setStatus("已导出到 \(dest)")
                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: dest)])
            }
        }
    }

    private func showImport(localPath: String?) {
        let chosen: String?
        if let localPath {
            chosen = localPath
        } else {
            let panel = NSOpenPanel()
            panel.canChooseDirectories = true
            panel.canChooseFiles = false
            panel.prompt = "选择要导入的目录"
            NSApp.activate(ignoringOtherApps: true)
            chosen = panel.runModal() == .OK ? panel.url?.path : nil
        }
        guard let dir = chosen else { return }
        guard let repoURL = Dialog.ask("导入到版本库", "输入目标版本库 URL：", value: "", placeholder: "https://svn.example.com/repo/trunk"), !repoURL.isEmpty else { return }
        guard let msg = Dialog.ask("导入说明", "输入本次导入的提交说明：", value: "Initial import"), !msg.isEmpty else { return }
        launch(title: "导入", actionArgs: SvnCommands.importDir(localPath: dir, repoURL: repoURL, message: msg), cwd: URL(fileURLWithPath: dir), write: false, password: nil, username: nil, trust: false, promptsLeft: 2) { [weak self] res in
            if res.code == 0 {
                self?.main?.setStatus("导入完成：\(repoURL)")
            }
        }
    }

    private func showCreateRepo(initialPath: String) {
        let win = CreateRepoWindow(initialPath: initialPath) { [weak self] path, createLayout, layoutMsg in
            guard let self, let database = self.database else { return }
            let svnPath = database.loadSettings().svnPath
            let svnadmin = SvnCommands.svnadminPath(from: svnPath)
            guard FileManager.default.isExecutableFile(atPath: svnadmin) else {
                Dialog.info("找不到 svnadmin", "未找到可执行文件：\(svnadmin)")
                return
            }
            DispatchQueue.global(qos: .userInitiated).async {
                try? FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
                let task = SvnTask()
                let res = task.run(exe: svnadmin, args: ["create", path], cwd: URL(fileURLWithPath: path)) { _ in }
                DispatchQueue.main.async {
                    guard res.code == 0 else {
                        Dialog.info("创建本地版本库失败", res.combinedText)
                        return
                    }
                    let repoURL = URL(fileURLWithPath: path).absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                    let finishUI = {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(repoURL, forType: .string)
                        if Dialog.confirm("本地版本库已创建", "地址已复制到剪贴板：\n\(repoURL)\n\n是否立即检出该版本库？", ok: "立即检出") {
                            self.showCheckout(initialURL: createLayout ? "\(repoURL)/trunk" : repoURL)
                        }
                    }
                    if createLayout {
                        let dirs = ["\(repoURL)/trunk", "\(repoURL)/branches", "\(repoURL)/tags"]
                        self.launch(title: "创建标准布局", actionArgs: SvnCommands.mkdirURL(dirs, message: layoutMsg), cwd: URL(fileURLWithPath: path), write: false, password: nil, username: nil, trust: false, promptsLeft: 1, quiet: true) { _ in
                            finishUI()
                        }
                    } else {
                        finishUI()
                    }
                }
            }
        }
        show(win)
    }

    // MARK: - 搁置项 / 补丁 / 追溯

    private func shelveChanges(paths: [String], root: URL) {
        guard let name = Dialog.ask("搁置修改", "为本次暂存的修改起一个名字（如 wip-login）：", value: "wip"), !name.isEmpty else { return }
        launch(title: "搁置修改", actionArgs: SvnCommands.shelve(name: name, paths: paths, message: nil), cwd: root, write: true, password: nil, username: nil, trust: false, promptsLeft: 1) { [weak self] res in
            if res.code == 0 {
                self?.monitor?.scan(root: root.path)
                self?.main?.setStatus("已搁置修改：\(name)")
            }
        }
    }

    private func showShelves(root: URL) {
        func fetchList(_ done: @escaping ([ShelfItem]) -> Void) {
            launch(title: "读取搁置项", actionArgs: SvnCommands.shelfList(), cwd: root, write: false, password: nil, username: nil, trust: false, promptsLeft: 1, quiet: true) { res in
                done(res.code == 0 ? SvnXML.parseShelves(res.stdoutText) : [])
            }
        }
        fetchList { [weak self] items in
            guard let self else { return }
            let handlers = ShelvesWindow.Handlers(
                onDiff: { [weak self] name in
                    self?.launch(title: "搁置差异", actionArgs: SvnCommands.shelfDiff(name: name), cwd: root, write: false, password: nil, username: nil, trust: false, promptsLeft: 1, quiet: true) { res in
                        self?.show(UnifiedDiffWindow(title: "搁置差异 — \(name)", diffText: res.stdoutText.isEmpty ? res.combinedText : res.stdoutText, defaultPatchName: "\(name).patch"))
                    }
                },
                onUnshelve: { [weak self] name, done in
                    self?.launch(title: "恢复搁置项", actionArgs: SvnCommands.unshelve(name: name), cwd: root, write: true, password: nil, username: nil, trust: false, promptsLeft: 1) { _ in
                        self?.monitor?.scan(root: root.path)
                        fetchList(done)
                    }
                },
                onDrop: { [weak self] name, done in
                    self?.launch(title: "丢弃搁置项", actionArgs: SvnCommands.shelfDrop(name: name), cwd: root, write: true, password: nil, username: nil, trust: false, promptsLeft: 1) { _ in
                        fetchList(done)
                    }
                },
                onRefresh: { done in fetchList(done) }
            )
            self.show(ShelvesWindow(rootPath: root.path, items: items, handlers: handlers))
        }
    }

    private func createPatch(paths: [String], root: URL) {
        launch(title: "生成补丁", actionArgs: SvnCommands.diff(paths), cwd: root, write: false, password: nil, username: nil, trust: false, promptsLeft: 1, quiet: true) { res in
            guard res.code == 0 else { Dialog.info("创建补丁失败", res.combinedText); return }
            let content = res.stdoutText
            guard !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                Dialog.info("创建补丁", "当前没有可生成补丁的改动。")
                return
            }
            let baseName = URL(fileURLWithPath: paths.first ?? root.path).lastPathComponent
            Dialog.savePatch(defaultName: "\(baseName).patch", content: content)
        }
    }

    private func applyPatch(targetDir: String, root: URL) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.prompt = "选择补丁文件"
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let patchURL = panel.url else { return }
        launch(title: "预演补丁", actionArgs: SvnCommands.applyPatch(patchFile: patchURL.path, targetPath: targetDir, dryRun: true), cwd: root, write: false, password: nil, username: nil, trust: false, promptsLeft: 1, quiet: true) { [weak self] preview in
            guard let self else { return }
            let summary = preview.combinedText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard Dialog.confirm("应用补丁", "预演结果：\n\(summary.isEmpty ? "（无输出）" : summary)\n\n确定应用补丁「\(patchURL.lastPathComponent)」？", ok: "应用补丁") else { return }
            self.launch(title: "应用补丁", actionArgs: SvnCommands.applyPatch(patchFile: patchURL.path, targetPath: targetDir, dryRun: false), cwd: root, write: true, password: nil, username: nil, trust: false, promptsLeft: 1) { _ in
                self.monitor?.scan(root: root.path)
            }
        }
    }

    private func showBlame(path: String, cwd: URL) {
        guard !isDirectory(path) else {
            Dialog.info("追溯", "「追溯 (Blame)」仅支持单个文件。")
            return
        }
        launch(title: "追溯", actionArgs: SvnCommands.blame(path), cwd: cwd, write: false, password: nil, username: nil, trust: false, promptsLeft: 2, quiet: true) { [weak self] res in
            guard res.code == 0 else {
                Dialog.info("追溯失败", res.combinedText)
                return
            }
            let localContent = (try? String(contentsOfFile: path, encoding: .utf8)) ?? ""
            let lines = SvnXML.parseBlame(res.stdoutText, content: localContent)
            self?.show(BlameWindow(filePath: path, lines: lines))
        }
    }

    // MARK: - 提交 / 检视修改 / 日志 / 比较

    private func prepareCommit(paths: [String], cwd: URL) {
        launch(title: "读取状态", actionArgs: SvnCommands.status(cwd.path), cwd: cwd, write: false, password: nil, username: nil, trust: false, promptsLeft: 2, quiet: true) { [weak self] result in
            guard let self, result.code == 0 else {
                Dialog.info("无法读取状态", result.combinedText)
                return
            }
            let wanted = Set(paths)
            let entries = SvnXML.parseStatus(result.stdoutText, cwd: cwd).filter { entry in
                guard ["added", "modified", "deleted", "replaced", "conflicted", "unversioned"].contains(entry.item) else { return false }
                return wanted.contains { target in
                    PathID.isInside(entry.path, root: target)
                        || PathID.isInside(target, root: entry.path)
                }
            }
            guard !entries.isEmpty else {
                Dialog.info("提交", "没有可提交或可纳入版本控制的改动。")
                return
            }
            let history = self.database?.loadSettings().commitMessageHistory ?? []
            let wcURL = self.database?.workingCopy(containing: cwd.path)?.url ?? ""
            let target = CommitTarget.resolve(
                paths: paths,
                wcRoot: cwd.path,
                wcURL: wcURL,
                entries: entries,
                isDirectory: { self.isDirectory($0) }
            )
            let window = CommitWindow(
                target: target,
                entries: entries,
                explicitPaths: Set(paths.map(PathID.normalize)),
                history: history,
                onDiff: { [weak self] entry in
                    self?.showBaseDiff(entry.path, cwd: cwd)
                },
                onShowLog: { [weak self] in
                    self?.showLog(target.targetPath, cwd: cwd)
                },
                onCommit: { [weak self] message, chosen, unversionedToAdd in
                    guard let self else { return }
                    let doCommit: ([String]) -> Void = { commitPaths in
                        self.launch(title: "提交", actionArgs: SvnCommands.commit(commitPaths, message: message), cwd: cwd, write: true, password: nil, username: nil, trust: false, promptsLeft: 2) { result in
                            self.monitor?.scan(root: cwd.path)
                            guard result.code == 0 else { return }
                            self.database?.rememberCommitMessage(message)
                            if let revision = CommitOutput.revision(from: result.combinedText) {
                                self.main?.setStatus("提交完成 r\(revision)")
                            } else {
                                self.main?.setStatus("提交完成")
                            }
                        }
                    }
                    if unversionedToAdd.isEmpty {
                        doCommit(chosen)
                    } else {
                        self.launch(title: "纳入版本控制", actionArgs: SvnCommands.add(unversionedToAdd, depth: "infinity"), cwd: cwd, write: true, password: nil, username: nil, trust: false, promptsLeft: 1, quiet: true) { addRes in
                            guard addRes.code == 0 else {
                                self.monitor?.scan(root: cwd.path)
                                Dialog.info("添加未版本化文件失败", addRes.combinedText)
                                return
                            }
                            let commitPaths = CommitOutput.mergeAddedAncestors(
                                chosen: chosen,
                                addOutput: addRes.stdoutText,
                                cwd: cwd
                            )
                            doCommit(commitPaths)
                        }
                    }
                }
            )
            self.show(window)
        }
    }

    private func showChanges(_ root: URL) {
        func fetchStatus(_ done: @escaping ([StatusEntry]) -> Void) {
            launch(title: "检视修改", actionArgs: SvnCommands.status(root.path), cwd: root, write: false, password: nil, username: nil, trust: false, promptsLeft: 2, quiet: true) { result in
                guard result.code == 0 else {
                    Dialog.info("检视修改", result.combinedText)
                    done([])
                    return
                }
                done(SvnXML.parseStatus(result.stdoutText, cwd: root).filter { $0.badge != nil })
            }
        }
        fetchStatus { [weak self] entries in
            guard let self else { return }
            let handlers = ChangesWindow.Handlers(
                onDiff: { [weak self] entry in self?.showBaseDiff(entry.path, cwd: root) },
                onCommit: { [weak self] paths in self?.prepareCommit(paths: paths, cwd: root) },
                onAdd: { [weak self] paths in
                    self?.launch(title: "增加", actionArgs: SvnCommands.add(paths, depth: "infinity"), cwd: root, write: true, password: nil, username: nil, trust: false, promptsLeft: 1) { _ in
                        self?.monitor?.scan(root: root.path)
                    }
                },
                onRevert: { [weak self] paths in
                    guard Dialog.confirm("恢复", "将撤销所选 \(paths.count) 项的本地已版本化修改，确定继续？", ok: "恢复") else { return }
                    let recursive = paths.contains { self?.isDirectory($0) == true }
                    self?.launch(title: "恢复", actionArgs: SvnCommands.revert(paths, recursive: recursive), cwd: root, write: true, password: nil, username: nil, trust: false, promptsLeft: 1) { _ in
                        self?.monitor?.scan(root: root.path)
                    }
                },
                onResolve: { [weak self] paths in
                    self?.resolveConflict(paths, accept: "working", root: root)
                },
                onShelve: { [weak self] paths in self?.shelveChanges(paths: paths, root: root) },
                onCreatePatch: { [weak self] paths in self?.createPatch(paths: paths, root: root) },
                onRefresh: { done in fetchStatus(done) }
            )
            self.show(ChangesWindow(rootPath: root.path, entries: entries, handlers: handlers))
        }
    }

    private func showLog(_ path: String, cwd: URL) {
        launch(title: "日志", actionArgs: SvnCommands.log(path, limit: 50), cwd: cwd, write: false, password: nil, username: nil, trust: false, promptsLeft: 2, quiet: true) { [weak self] result in
            guard result.code == 0 else {
                Dialog.info("日志", result.combinedText)
                return
            }
            let entries = SvnXML.parseLog(result.stdoutText)
            let name = URL(fileURLWithPath: path).lastPathComponent
            let window = LogWindow(
                title: "日志 — \(name)",
                entries: entries,
                onDiff: { [weak self] entry in
                    self?.launch(title: "r\(entry.revision)", actionArgs: SvnCommands.diffRevision(path, revision: entry.revision), cwd: cwd, write: false, password: nil, username: nil, trust: false, promptsLeft: 1, quiet: true) { diff in
                        let text = diff.stdoutText.isEmpty ? diff.combinedText : diff.stdoutText
                        self?.show(UnifiedDiffWindow(title: "差异 r\(entry.revision) — \(name)", diffText: text, defaultPatchName: "r\(entry.revision).patch"))
                    }
                },
                onUpdateToRev: { [weak self] rev in
                    guard Dialog.confirm("更新至 r\(rev)", "确定将「\(name)」更新到修订版本 r\(rev)？", ok: "更新") else { return }
                    self?.runUpdate(paths: [path], revision: rev, cwd: cwd)
                },
                onLoadMore: { [weak self] startRev, done in
                    self?.launch(title: "加载更多日志", actionArgs: SvnCommands.log(path, limit: 50, startRevision: startRev), cwd: cwd, write: false, password: nil, username: nil, trust: false, promptsLeft: 1, quiet: true) { moreRes in
                        done(moreRes.code == 0 ? SvnXML.parseLog(moreRes.stdoutText) : [])
                    }
                }
            )
            self?.show(window)
        }
    }

    private func showBaseDiff(_ path: String, cwd: URL) {
        let tool = database?.loadSettings().externalDiffTool ?? ""
        let name = URL(fileURLWithPath: path).lastPathComponent
        launch(title: "比较", actionArgs: SvnCommands.catBase(path), cwd: cwd, write: false, password: nil, username: nil, trust: false, promptsLeft: 2, quiet: true) { [weak self] base in
            guard let self else { return }
            if base.code != 0 {
                self.launch(title: "比较", actionArgs: SvnCommands.diff([path]), cwd: cwd, write: false, password: nil, username: nil, trust: false, promptsLeft: 1, quiet: true) { diff in
                    self.show(UnifiedDiffWindow(title: "比较 — \(name)", diffText: diff.combinedText, defaultPatchName: "\(name).patch"))
                }
                return
            }
            let local = (try? Data(contentsOf: URL(fileURLWithPath: path))) ?? Data()
            if !tool.isEmpty {
                let temp = FileManager.default.temporaryDirectory.appendingPathComponent("macsvn-base-\(UUID().uuidString)-\(name)")
                try? base.stdout.write(to: temp)
                let task = Process()
                task.executableURL = URL(fileURLWithPath: tool)
                task.arguments = [temp.path, path]
                try? task.run()
                return
            }
            if base.stdout.prefix(8000).contains(0) || local.prefix(8000).contains(0) {
                self.show(TextWindow(title: "比较 — \(name)", text: "二进制文件不同（BASE: \(base.stdout.count) 字节，工作副本: \(local.count) 字节）。"))
                return
            }
            let left = String(data: base.stdout, encoding: .utf8) ?? ""
            let right = String(data: local, encoding: .utf8) ?? ""
            self.show(DiffWindow(
                title: "比较 — \(name)",
                leftTitle: "BASE 版本",
                left: left,
                rightTitle: "工作副本",
                right: right,
                onExportPatch: { [weak self] in
                    self?.createPatch(paths: [path], root: cwd)
                }
            ))
        }
    }

    private func showTwoDiff(_ old: String, _ new: String, cwd: URL) {
        let oldData = (try? Data(contentsOf: URL(fileURLWithPath: old))) ?? Data()
        let newData = (try? Data(contentsOf: URL(fileURLWithPath: new))) ?? Data()
        if !isDirectory(old), !isDirectory(new),
           !oldData.prefix(8000).contains(0), !newData.prefix(8000).contains(0),
           let left = String(data: oldData, encoding: .utf8),
           let right = String(data: newData, encoding: .utf8) {
            let lName = URL(fileURLWithPath: old).lastPathComponent
            let rName = URL(fileURLWithPath: new).lastPathComponent
            show(DiffWindow(title: "比较：\(lName) ↔ \(rName)", leftTitle: lName, left: left, rightTitle: rName, right: right))
            return
        }
        launch(title: "比较", actionArgs: SvnCommands.diffTwo(old: old, new: new), cwd: cwd, write: false, password: nil, username: nil, trust: false, promptsLeft: 2, quiet: true) { [weak self] result in
            self?.show(UnifiedDiffWindow(title: "比较两者", diffText: result.combinedText))
        }
    }

    private func copyURL(_ paths: [String]) {
        guard let path = paths.first else { return }
        let cwd = isDirectory(path)
            ? URL(fileURLWithPath: path)
            : URL(fileURLWithPath: path).deletingLastPathComponent()
        launch(title: "复制 URL", actionArgs: SvnCommands.info([path]), cwd: cwd, write: false, password: nil, username: nil, trust: false, promptsLeft: 2, quiet: true) { [weak self] result in
            guard result.code == 0, let info = SvnXML.parseInfo(result.stdoutText), !info.url.isEmpty else {
                Dialog.info("复制 URL", result.combinedText)
                return
            }
            let readableURL = URLDisplay.decode(info.url)
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(readableURL, forType: .string)
            self?.main?.setStatus("已复制 URL：\(readableURL)")
        }
    }

    private func refresh(_ paths: [String]) {
        guard let database else { return }
        let roots = Set(paths.compactMap { database.workingCopy(containing: $0)?.path })
        if roots.isEmpty {
            database.loadWorkingCopies().forEach { monitor?.scan(root: $0.path) }
        } else {
            roots.forEach { monitor?.scan(root: $0) }
        }
    }

    private func showCheckout(initialURL: String = "") {
        let window = CheckoutWindow(initialURL: initialURL) { [weak self] url, revision, depth, parent, name in
            guard RevisionInput.isValid(revision) || revision.isEmpty else {
                Dialog.info("修订版本无效", "只接受数字或 {日期}。")
                return
            }
            let target = URL(fileURLWithPath: parent).appendingPathComponent(name).path
            self?.launch(title: "检出", actionArgs: SvnCommands.checkout(url: url, target: target, revision: revision.isEmpty ? nil : revision, depth: depth), cwd: URL(fileURLWithPath: parent), write: true, password: nil, username: nil, trust: false, promptsLeft: 2) { result in
                guard result.code == 0 else { return }
                self?.register(paths: [target])
            }
        }
        show(window)
    }

    private func withPaths(_ invocation: CommandInvocation, _ paths: [String], then: @escaping ([String]) -> Void) {
        guard let database else { return }
        let configured = database.loadSettings().asksForPaths(invocation.action)
        let ask = invocation.shift ? !configured : configured
        guard ask else {
            then(paths)
            return
        }
        let window = PathPickWindow(paths: paths) { chosen in
            if let chosen, !chosen.isEmpty { then(chosen) }
        }
        show(window)
    }

    private func launch(
        title: String,
        actionArgs: [String],
        cwd: URL,
        write: Bool,
        password: String?,
        username: String?,
        trust: Bool,
        promptsLeft: Int,
        quiet: Bool = false,
        onStart: ((SvnTask, String) -> Void)? = nil,
        onChunk: ((String) -> Void)? = nil,
        finish: @escaping (SvnResult) -> Void
    ) {
        guard let database else { return }
        let exe = database.loadSettings().svnPath
        guard FileManager.default.isExecutableFile(atPath: exe) else {
            Dialog.info("找不到 svn", exe)
            return
        }
        let root = PathID.normalize(cwd.path)
        if write {
            if busy.contains(root) {
                Dialog.info("工作副本正忙", "请等当前写入命令结束。")
                return
            }
            busy.insert(root)
        }
        let account = database.workingCopy(containing: cwd.path)?.repositoryRoot ?? ""
        let name = username ?? database.workingCopy(containing: cwd.path)?.username
        let args = SvnCommands.globals(interactive: password != nil, username: name, trust: trust) + actionArgs
        let displayCommand = SvnTask.display(exe: exe, args: args)
        let deferWindow = !quiet && database.loadSettings().hideProgressOnSuccess
        let progress = ProgressWindow()
        var presented = false
        if !quiet, !deferWindow {
            keep(progress)
            progress.present(title: title, command: displayCommand)
            presented = true
        }
        let task = SvnTask()
        progress.onStop = { task.cancel() }
        onStart?(task, displayCommand)
        DispatchQueue.global(qos: .userInitiated).async {
            let result: SvnResult
            if let password {
                result = task.runPty(exe: exe, args: args, cwd: cwd, username: name ?? "", password: password) { chunk in
                    if presented { progress.append(chunk) }
                    onChunk?(chunk)
                }
            } else {
                result = task.run(exe: exe, args: args, cwd: cwd) { chunk in
                    if presented { progress.append(chunk) }
                    onChunk?(chunk)
                }
            }
            DispatchQueue.main.async {
                if write { self.busy.remove(root) }
                if !quiet {
                    if presented {
                        progress.finish(result)
                    } else if result.code != 0 {
                        self.keep(progress)
                        progress.present(title: title, command: displayCommand)
                        progress.append(result.combinedText)
                        progress.finish(result)
                    }
                }
                AppLog.write("\(result.display) -> \(result.code)")
                if result.code != 0, promptsLeft > 0, SvnFailure.isCertificate(result), !trust,
                   Dialog.confirm("证书不受信任", "是否只对下一次尝试临时信任服务器证书？", ok: "临时信任") {
                    self.launch(title: title, actionArgs: actionArgs, cwd: cwd, write: write, password: password, username: name, trust: true, promptsLeft: promptsLeft - 1, quiet: quiet, onStart: onStart, onChunk: onChunk, finish: finish)
                    return
                }
                if result.code != 0, promptsLeft > 0, SvnFailure.isAuth(result) {
                    if password == nil, let saved = KeychainPassword.load(account: account), !saved.isEmpty {
                        self.launch(title: title, actionArgs: actionArgs, cwd: cwd, write: write, password: saved, username: name, trust: trust, promptsLeft: promptsLeft - 1, quiet: quiet, onStart: onStart, onChunk: onChunk, finish: finish)
                        return
                    }
                    if let entered = Dialog.credentials(host: account.isEmpty ? cwd.path : account, username: name ?? "") {
                        if entered.save { KeychainPassword.save(account: account.isEmpty ? cwd.path : account, password: entered.password) }
                        if var copy = database.workingCopy(containing: cwd.path) {
                            copy.username = entered.user
                            database.upsert(copy)
                        }
                        self.launch(title: title, actionArgs: actionArgs, cwd: cwd, write: write, password: entered.password, username: entered.user, trust: trust, promptsLeft: promptsLeft - 1, quiet: quiet, onStart: onStart, onChunk: onChunk, finish: finish)
                        return
                    }
                }
                if result.code == 0 { self.main?.setStatus("\(title) 完成") }
                finish(result)
            }
        }
    }

    private func runUpdate(paths: [String], revision: String?, cwd: URL) {
        guard !paths.isEmpty else { return }
        let normalizedPaths = paths.map(PathID.normalize)
        let targetTitle: String
        let displayBasePath: String
        let targetSubtitle: String
        if normalizedPaths.count == 1 {
            let only = normalizedPaths[0]
            targetTitle = URL(fileURLWithPath: only).lastPathComponent
            displayBasePath = isDirectory(only) ? only : PathID.normalize(cwd.path)
            targetSubtitle = revision.map { "\(only) · 目标版本 \($0)" } ?? only
        } else {
            targetTitle = "\(cwd.lastPathComponent)（\(normalizedPaths.count) 项）"
            displayBasePath = PathID.normalize(cwd.path)
            targetSubtitle = revision.map { "\(cwd.path)（共 \(normalizedPaths.count) 项）· 目标版本 \($0)" }
                ?? "\(cwd.path)（共 \(normalizedPaths.count) 项）"
        }
        let title = revision.map { "更新至 \($0)" } ?? "更新"
        var updateWindow: UpdateWindow?
        launch(
            title: title,
            actionArgs: SvnCommands.update(normalizedPaths, revision: revision),
            cwd: cwd,
            write: true,
            password: nil,
            username: nil,
            trust: false,
            promptsLeft: 2,
            quiet: true,
            onStart: { [weak self] task, command in
                guard let self else { return }
                if let existing = updateWindow {
                    existing.beginAttempt(command: command, isRetry: true) { task.cancel() }
                } else {
                    let win = UpdateWindow(
                        targetTitle: targetTitle,
                        targetSubtitle: targetSubtitle,
                        displayBasePath: displayBasePath,
                        cwd: cwd,
                        command: command,
                        onStop: { task.cancel() }
                    )
                    updateWindow = win
                    self.show(win)
                }
            },
            onChunk: { chunk in
                updateWindow?.appendChunk(chunk)
            },
            finish: { [weak self] result in
                guard let self else { return }
                self.monitor?.scan(root: cwd.path)
                let summary = UpdateOutput.parse(result.combinedText, cwd: cwd)
                updateWindow?.finish(result: result, summary: summary)
                if result.cancelled {
                    self.main?.setStatus("更新已停止")
                } else if result.code != 0 {
                    self.main?.setStatus("更新失败（退出码 \(result.code)）")
                } else if summary.hasChanges {
                    var text = "已更新 \(summary.entries.count) 项"
                    if let rev = summary.revision { text += "，当前 r\(rev)" }
                    self.main?.setStatus(text)
                } else if let rev = summary.revision {
                    self.main?.setStatus("已是最新（r\(rev)）")
                } else {
                    self.main?.setStatus("已是最新")
                }
                updateWindow = nil
            }
        )
    }

    private func paste(paths: [String], root: URL) {
        guard let database else { return }
        let clip = database.loadClipboard()
        guard !clip.paths.isEmpty else {
            Dialog.info("粘贴", "先用「复制/移动」里的「复制到剪贴板」或「剪切到剪贴板」。")
            return
        }
        guard let target = paths.first else { return }
        guard isDirectory(target) else {
            Dialog.info("粘贴", "请选中一个文件夹作为目标。")
            return
        }
        let sources = clip.paths.filter { PathID.normalize($0) != PathID.normalize(target) }
        guard !sources.isEmpty else {
            Dialog.info("来源和目标相同", "无法粘贴到同一目录。")
            return
        }
        let args = clip.isMove
            ? SvnCommands.move(sources, to: target)
            : SvnCommands.copy(sources, to: target)
        let title = clip.isMove ? "移动" : "复制"
        launch(title: title, actionArgs: args, cwd: root, write: true, password: nil, username: nil, trust: false, promptsLeft: 2) { [weak self] result in
            guard result.code == 0 else { return }
            var cleared = database.loadClipboard()
            cleared.paths = []
            database.saveClipboard(cleared)
            self?.monitor?.scan(root: root.path)
        }
    }

    private func isDirectory(_ path: String) -> Bool {
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &isDir) && isDir.boolValue
    }

    private func show(_ controller: NSWindowController) {
        (NSApp.delegate as? AppDelegate)?.ensureDockVisible()
        keep(controller)
        controller.showWindow(nil)
        controller.window?.orderFrontRegardless()
        NSApp.activate(ignoringOtherApps: true)
    }

    private func keep(_ controller: NSWindowController) {
        windows.append(controller)
        controller.window?.delegate = self
        controller.window?.isReleasedWhenClosed = false
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        windows.removeAll { $0.window == window }
    }
}
