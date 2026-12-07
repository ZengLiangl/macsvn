import Foundation

enum SvnCommands {
    static func globals(interactive: Bool, username: String?, trust: Bool) -> [String] {
        var args: [String] = []
        if !interactive {
            args.append("--non-interactive")
        }
        if trust {
            args.append("--trust-server-cert-failures=unknown-ca,cn-mismatch,expired,not-yet-valid,other")
        }
        if let username, !username.isEmpty {
            args.append(contentsOf: ["--username", username])
        }
        return args
    }

    static func version() -> [String] { ["--version", "--quiet"] }
    static func info(_ paths: [String]) -> [String] { ["info", "--xml", "--"] + paths }
    static func status(_ path: String) -> [String] { ["status", "--xml", "--", path] }

    static func update(_ paths: [String], revision: String?) -> [String] {
        var args = ["update"]
        if let revision, !revision.isEmpty { args.append(contentsOf: ["-r", revision]) }
        return args + ["--"] + paths
    }

    static func commit(_ paths: [String], message: String) -> [String] {
        ["commit", "-m", message, "--"] + paths
    }

    static func add(_ paths: [String], depth: String) -> [String] {
        // --parents 必需：depth=empty 的稀疏检出里，目标文件的上级目录常常还没纳入
        // 版本控制，不带 --parents 会报 E150000「Can't find parent directory's node」。
        ["add", "--parents", "--depth", depth, "--"] + paths
    }

    static func revert(_ paths: [String], recursive: Bool) -> [String] {
        var args = ["revert"]
        if recursive { args.append("-R") }
        return args + ["--"] + paths
    }

    static func delete(_ paths: [String]) -> [String] { ["delete", "--"] + paths }

    static func deleteURL(_ url: String, message: String) -> [String] {
        ["delete", "-m", message, "--", URLDisplay.encodeForSvn(url)]
    }

    static func copy(_ paths: [String], to target: String) -> [String] {
        ["copy", "--parents", "--"] + paths + [target]
    }

    static func copyURL(from source: String, to target: String, message: String) -> [String] {
        ["copy", "--parents", "-m", message, "--", URLDisplay.encodeForSvn(source), URLDisplay.encodeForSvn(target)]
    }

    static func move(_ paths: [String], to target: String) -> [String] {
        ["move", "--parents", "--"] + paths + [target]
    }

    static func moveURL(from source: String, to target: String, message: String) -> [String] {
        ["move", "--parents", "-m", message, "--", URLDisplay.encodeForSvn(source), URLDisplay.encodeForSvn(target)]
    }

    static func mkdir(_ path: String) -> [String] {
        ["mkdir", "--parents", "--", path]
    }

    static func mkdirURL(_ urls: [String], message: String) -> [String] {
        ["mkdir", "--parents", "-m", message, "--"] + urls.map(URLDisplay.encodeForSvn)
    }

    static func lock(_ paths: [String], message: String?) -> [String] {
        var args = ["lock"]
        if let message, !message.isEmpty { args.append(contentsOf: ["-m", message]) }
        return args + ["--"] + paths
    }

    static func unlock(_ paths: [String]) -> [String] { ["unlock", "--"] + paths }

    /// 找出带 svn:needs-lock 的路径，决定「加锁」菜单是否可用
    static func needsLock(_ root: String) -> [String] {
        ["propget", "-R", "--xml", "svn:needs-lock", "--", root]
    }

    // 冲突解决
    static func resolve(_ paths: [String], accept: String) -> [String] {
        ["resolve", "--accept", accept, "--"] + paths
    }

    // 属性管理
    static func proplist(_ path: String) -> [String] {
        ["proplist", "--xml", "-v", "--", path]
    }

    static func propget(_ name: String, path: String) -> [String] {
        ["propget", name, "--", path]
    }

    static func propset(_ name: String, value: String, path: String, recursive: Bool = false) -> [String] {
        var args = ["propset"]
        if recursive { args.append("-R") }
        args.append(contentsOf: [name, value, "--", path])
        return args
    }

    static func propdel(_ name: String, path: String, recursive: Bool = false) -> [String] {
        var args = ["propdel"]
        if recursive { args.append("-R") }
        args.append(contentsOf: [name, "--", path])
        return args
    }

    // 比较 / 日志 / 追溯
    static func diff(_ paths: [String]) -> [String] { ["diff", "--"] + paths }

    static func diffRevision(_ path: String, revision: String) -> [String] {
        ["diff", "-c", revision, "--", path]
    }

    static func diffTwo(old: String, new: String) -> [String] {
        ["diff", "--old", old, "--new", new]
    }

    static func catBase(_ path: String) -> [String] { ["cat", "-r", "BASE", "--", path] }
    static func cat(_ target: String, revision: String? = nil) -> [String] {
        var args = ["cat"]
        if let revision, !revision.isEmpty { args.append(contentsOf: ["-r", revision]) }
        return args + ["--", URLDisplay.encodeForSvn(target)]
    }

    static func log(_ path: String, limit: Int = 50, startRevision: String? = nil) -> [String] {
        var args = ["log", "--xml", "-v", "-l", "\(limit)"]
        if let startRevision, !startRevision.isEmpty {
            args.append(contentsOf: ["-r", "\(startRevision):1"])
        }
        return args + ["--", path]
    }

    static func blame(_ path: String, revision: String? = nil) -> [String] {
        var args = ["blame", "--xml"]
        if let revision, !revision.isEmpty { args.append(contentsOf: ["-r", revision]) }
        return args + ["--", path]
    }

    // 分支 / 切换 / 合并 / 重定位
    static func switchURL(_ url: String, path: String, revision: String? = nil) -> [String] {
        var args = ["switch"]
        if let revision, !revision.isEmpty { args.append(contentsOf: ["-r", revision]) }
        return args + ["--", URLDisplay.encodeForSvn(url), path]
    }

    static func merge(sourceURL: String, targetPath: String, revisionRange: String?, dryRun: Bool) -> [String] {
        var args = ["merge"]
        if dryRun { args.append("--dry-run") }
        if let range = revisionRange?.trimmingCharacters(in: .whitespacesAndNewlines), !range.isEmpty {
            if range.hasPrefix("-") {
                args.append(range)
            } else {
                args.append(contentsOf: ["-c", range])
            }
        }
        return args + ["--", URLDisplay.encodeForSvn(sourceURL), targetPath]
    }

    static func mergeinfo(sourceURL: String, targetPath: String, showRevs: String) -> [String] {
        ["mergeinfo", "--show-revs", showRevs, "--", URLDisplay.encodeForSvn(sourceURL), targetPath]
    }

    static func relocate(from oldURL: String, to newURL: String, path: String) -> [String] {
        ["relocate", URLDisplay.encodeForSvn(oldURL), URLDisplay.encodeForSvn(newURL), path]
    }

    // 版本库浏览 / 导出 / 导入
    static func list(_ url: String, revision: String? = nil) -> [String] {
        var args = ["list", "--xml"]
        if let revision, !revision.isEmpty { args.append(contentsOf: ["-r", revision]) }
        return args + ["--", URLDisplay.encodeForSvn(url)]
    }

    static func export(source: String, destination: String, revision: String? = nil, force: Bool = true) -> [String] {
        var args = ["export"]
        if force { args.append("--force") }
        if let revision, !revision.isEmpty { args.append(contentsOf: ["-r", revision]) }
        return args + ["--", URLDisplay.encodeForSvn(source), destination]
    }

    static func importDir(localPath: String, repoURL: String, message: String) -> [String] {
        ["import", "-m", message, "--", localPath, URLDisplay.encodeForSvn(repoURL)]
    }

    // 搁置项 (SVN 1.10+)
    static func shelve(name: String, paths: [String], message: String?) -> [String] {
        var args = ["x-shelve"]
        if let message, !message.isEmpty { args.append(contentsOf: ["-m", message]) }
        args.append(name)
        if !paths.isEmpty {
            args.append("--")
            args.append(contentsOf: paths)
        }
        return args
    }

    static func shelfList() -> [String] { ["x-shelf-list"] }
    static func unshelve(name: String) -> [String] { ["x-unshelve", name] }
    static func shelfDrop(name: String) -> [String] { ["x-shelf-drop", name] }
    static func shelfDiff(name: String) -> [String] { ["x-shelf-diff", name] }

    // 补丁
    static func applyPatch(patchFile: String, targetPath: String, dryRun: Bool) -> [String] {
        var args = ["patch"]
        if dryRun { args.append("--dry-run") }
        return args + ["--", patchFile, targetPath]
    }

    // 清理 / 检出 / 升级
    static func cleanup(_ path: String, unversioned: Bool, ignored: Bool) -> [String] {
        var args = ["cleanup"]
        if unversioned { args.append("--remove-unversioned") }
        if ignored { args.append("--remove-ignored") }
        return args + ["--", path]
    }

    static func upgrade(_ path: String) -> [String] {
        ["upgrade", "--", path]
    }

    static func checkout(url: String, target: String, revision: String?, depth: String? = nil) -> [String] {
        var args = ["checkout"]
        if let revision, !revision.isEmpty { args.append(contentsOf: ["-r", revision]) }
        if let depth, !depth.isEmpty, depth != "infinity" { args.append(contentsOf: ["--depth", depth]) }
        return args + ["--", URLDisplay.encodeForSvn(url), target]
    }

    /// 推导与当前 svn 同目录的 svnadmin 可执行文件。
    static func svnadminPath(from svnPath: String) -> String {
        let sibling = URL(fileURLWithPath: svnPath).deletingLastPathComponent().appendingPathComponent("svnadmin").path
        if FileManager.default.isExecutableFile(atPath: sibling) {
            return sibling
        }
        for candidate in ["/opt/homebrew/bin/svnadmin", "/usr/local/bin/svnadmin", "/usr/bin/svnadmin"] {
            if FileManager.default.isExecutableFile(atPath: candidate) {
                return candidate
            }
        }
        return sibling
    }
}

enum SvnFailure {
    static func isAuth(_ result: SvnResult) -> Bool {
        let text = result.combinedText.lowercased()
        return text.contains("e170001")
            || text.contains("e215004")
            || text.contains("authorization failed")
            || text.contains("authentication failed")
    }

    static func isCertificate(_ result: SvnResult) -> Bool {
        let text = result.combinedText.lowercased()
        return text.contains("certificate") && (text.contains("e230001") || text.contains("not trusted") || text.contains("issuer"))
    }
}
