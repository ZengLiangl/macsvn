import Foundation

public enum BadgeKind: String, Codable, Equatable {
    case normal
    case conflict
    case missing
    case modified
    case added
    case deleted
    case unversioned
    case locked

    public var rank: Int {
        switch self {
        case .conflict: return 7
        case .missing: return 6
        case .modified: return 5
        case .added: return 4
        case .deleted: return 3
        case .unversioned: return 2
        case .locked: return 1
        case .normal: return 0
        }
    }

    public static func from(item: String, hasLock: Bool) -> BadgeKind? {
        switch item {
        case "conflicted", "obstructed", "incomplete":
            return .conflict
        case "missing":
            return .missing
        case "modified", "merged", "replaced":
            return .modified
        case "added":
            return .added
        case "deleted":
            return .deleted
        case "unversioned":
            return .unversioned
        case "normal", "none", "external", "ignored":
            return hasLock ? .locked : nil
        default:
            return hasLock ? .locked : nil
        }
    }
}

public struct StatusEntry: Equatable {
    public var path: String
    public var item: String
    public var badge: BadgeKind?

    public init(path: String, item: String, badge: BadgeKind?) {
        self.path = path
        self.item = item
        self.badge = badge
    }

    public var chineseLabel: String {
        StatusLabels.chinese(for: item)
    }
}

public enum StatusLabels {
    public static func chinese(for item: String) -> String {
        switch item {
        case "modified": return "已修改"
        case "added": return "新添加"
        case "deleted": return "已删除"
        case "replaced": return "已替换"
        case "conflicted": return "有冲突"
        case "missing": return "缺失"
        case "unversioned": return "未版本化"
        case "ignored": return "已忽略"
        case "obstructed": return "被阻塞"
        case "incomplete": return "未完成"
        case "external": return "外部引用"
        case "normal": return "正常"
        case "merged": return "已合并"
        default: return item
        }
    }
}

public struct SvnPropertyEntry: Equatable {
    public var name: String
    public var value: String

    public init(name: String, value: String) {
        self.name = name
        self.value = value
    }
}

public struct RepoListEntry: Equatable {
    public var kind: String
    public var name: String
    public var size: Int64?
    public var revision: String
    public var author: String
    public var date: String

    public var isDirectory: Bool { kind == "dir" }

    public init(kind: String, name: String, size: Int64?, revision: String, author: String, date: String) {
        self.kind = kind
        self.name = name
        self.size = size
        self.revision = revision
        self.author = author
        self.date = date
    }
}

public struct BlameLine: Equatable {
    public var lineNumber: Int
    public var revision: String
    public var author: String
    public var date: String
    public var content: String

    public init(lineNumber: Int, revision: String, author: String, date: String, content: String) {
        self.lineNumber = lineNumber
        self.revision = revision
        self.author = author
        self.date = date
        self.content = content
    }
}

public struct ShelfItem: Equatable {
    public var name: String
    public var summary: String

    public init(name: String, summary: String) {
        self.name = name
        self.summary = summary
    }
}

public struct RepositoryInfo: Equatable {
    public var path: String
    public var url: String
    public var revision: String
    public var repositoryRoot: String
    public var relativeURL: String
    public var schedule: String
    public var depth: String
    public var wcRoot: String

    public init(
        path: String = "",
        url: String = "",
        revision: String = "",
        repositoryRoot: String = "",
        relativeURL: String = "",
        schedule: String = "",
        depth: String = "",
        wcRoot: String = ""
    ) {
        self.path = path
        self.url = url
        self.revision = revision
        self.repositoryRoot = repositoryRoot
        self.relativeURL = relativeURL
        self.schedule = schedule
        self.depth = depth
        self.wcRoot = wcRoot
    }
}

public struct LogEntry: Equatable {
    public var revision: String
    public var author: String
    public var date: String
    public var message: String
    public var paths: [String]

    public init(revision: String, author: String, date: String, message: String, paths: [String]) {
        self.revision = revision
        self.author = author
        self.date = date
        self.message = message
        self.paths = paths
    }
}

public struct WorkingCopy: Codable, Equatable, Identifiable {
    public var path: String
    public var url: String
    public var revision: String
    public var repositoryRoot: String
    public var username: String

    public var id: String { path }

    public init(path: String, url: String, revision: String, repositoryRoot: String, username: String = "") {
        self.path = path
        self.url = url
        self.revision = revision
        self.repositoryRoot = repositoryRoot
        self.username = username
    }
}

public struct AppSettings: Codable, Equatable {
    public var svnPath: String
    /// 从子菜单提到访达主菜单的动作（rawValue）。文档可配五项：提交、更新、比较、粘贴、加锁。
    public var promotedActions: [String]
    public var toolbarUsesSelection: Bool
    public var externalDiffTool: String
    public var commitMessageHistory: [String]
    /// 执行前先弹「选择路径」窗口的动作（rawValue）。文档：添加、删除、恢复、加锁。
    public var confirmCommands: [String]
    /// 命令执行成功时不弹进度窗口，只在失败时弹出来给出错信息。
    public var hideProgressOnSuccess: Bool
    /// 是否在系统顶部菜单栏常驻图标。
    public var showMenuBarItem: Bool
    /// 是否为无改动的已版本化项目显示绿色 ✓ 角标（默认关闭，仅改动项显示角标更清爽）。
    public var showNormalBadge: Bool
    /// 启动时是否自动检查 GitHub 新版本。
    public var autoCheckUpdates: Bool
    /// 是否在访达右键菜单中展示高级操作（分支、合并、属性、搁置、补丁、版本库等），默认关闭保持清爽。
    public var showAdvancedMenuActions: Bool
    /// 关闭所有窗口后隐藏 Dock 图标，仅在后台/菜单栏运行（默认开启）。
    public var hideDockWhenNoWindows: Bool

    public static var detected: AppSettings {
        AppSettings(
            svnPath: detectSvn(),
            promotedActions: [],
            toolbarUsesSelection: false,
            externalDiffTool: "",
            commitMessageHistory: [],
            confirmCommands: ["deleteVersioned"],
            hideProgressOnSuccess: true,
            showMenuBarItem: true,
            showNormalBadge: false,
            autoCheckUpdates: true,
            showAdvancedMenuActions: false,
            hideDockWhenNoWindows: true
        )
    }

    public func promotes(_ action: SvnAction) -> Bool {
        promotedActions.contains(action.rawValue)
    }

    public func asksForPaths(_ action: SvnAction) -> Bool {
        confirmCommands.contains(action.rawValue)
    }

    private enum CodingKeys: String, CodingKey {
        case svnPath, promotedActions, toolbarUsesSelection, externalDiffTool
        case commitMessageHistory, confirmCommands, hideProgressOnSuccess, showMenuBarItem, showNormalBadge, autoCheckUpdates, showAdvancedMenuActions, hideDockWhenNoWindows
        case promoteCommitAndUpdate
    }

    public init(
        svnPath: String,
        promotedActions: [String],
        toolbarUsesSelection: Bool,
        externalDiffTool: String,
        commitMessageHistory: [String],
        confirmCommands: [String],
        hideProgressOnSuccess: Bool = true,
        showMenuBarItem: Bool = true,
        showNormalBadge: Bool = false,
        autoCheckUpdates: Bool = true,
        showAdvancedMenuActions: Bool = false,
        hideDockWhenNoWindows: Bool = true
    ) {
        self.svnPath = svnPath
        self.promotedActions = promotedActions
        self.toolbarUsesSelection = toolbarUsesSelection
        self.externalDiffTool = externalDiffTool
        self.commitMessageHistory = commitMessageHistory
        self.confirmCommands = confirmCommands
        self.hideProgressOnSuccess = hideProgressOnSuccess
        self.showMenuBarItem = showMenuBarItem
        self.showNormalBadge = showNormalBadge
        self.autoCheckUpdates = autoCheckUpdates
        self.showAdvancedMenuActions = showAdvancedMenuActions
        self.hideDockWhenNoWindows = hideDockWhenNoWindows
    }

    public init(from decoder: Decoder) throws {
        let fallback = AppSettings.detected
        let c = try decoder.container(keyedBy: CodingKeys.self)
        svnPath = try c.decodeIfPresent(String.self, forKey: .svnPath) ?? fallback.svnPath
        toolbarUsesSelection = try c.decodeIfPresent(Bool.self, forKey: .toolbarUsesSelection) ?? fallback.toolbarUsesSelection
        externalDiffTool = try c.decodeIfPresent(String.self, forKey: .externalDiffTool) ?? ""
        commitMessageHistory = try c.decodeIfPresent([String].self, forKey: .commitMessageHistory) ?? []
        confirmCommands = try c.decodeIfPresent([String].self, forKey: .confirmCommands) ?? fallback.confirmCommands
        hideProgressOnSuccess = try c.decodeIfPresent(Bool.self, forKey: .hideProgressOnSuccess) ?? fallback.hideProgressOnSuccess
        showMenuBarItem = try c.decodeIfPresent(Bool.self, forKey: .showMenuBarItem) ?? fallback.showMenuBarItem
        showNormalBadge = try c.decodeIfPresent(Bool.self, forKey: .showNormalBadge) ?? fallback.showNormalBadge
        autoCheckUpdates = try c.decodeIfPresent(Bool.self, forKey: .autoCheckUpdates) ?? fallback.autoCheckUpdates
        showAdvancedMenuActions = try c.decodeIfPresent(Bool.self, forKey: .showAdvancedMenuActions) ?? fallback.showAdvancedMenuActions
        hideDockWhenNoWindows = try c.decodeIfPresent(Bool.self, forKey: .hideDockWhenNoWindows) ?? fallback.hideDockWhenNoWindows
        if let promoted = try c.decodeIfPresent([String].self, forKey: .promotedActions) {
            promotedActions = promoted
        } else {
            // 旧配置只有 promoteCommitAndUpdate，迁移成「提交+更新 进主菜单」
            let legacy = try c.decodeIfPresent(Bool.self, forKey: .promoteCommitAndUpdate) ?? true
            promotedActions = legacy ? ["commit", "update"] : []
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(svnPath, forKey: .svnPath)
        try c.encode(promotedActions, forKey: .promotedActions)
        try c.encode(toolbarUsesSelection, forKey: .toolbarUsesSelection)
        try c.encode(externalDiffTool, forKey: .externalDiffTool)
        try c.encode(commitMessageHistory, forKey: .commitMessageHistory)
        try c.encode(confirmCommands, forKey: .confirmCommands)
        try c.encode(hideProgressOnSuccess, forKey: .hideProgressOnSuccess)
        try c.encode(showMenuBarItem, forKey: .showMenuBarItem)
        try c.encode(showNormalBadge, forKey: .showNormalBadge)
        try c.encode(autoCheckUpdates, forKey: .autoCheckUpdates)
        try c.encode(showAdvancedMenuActions, forKey: .showAdvancedMenuActions)
        try c.encode(hideDockWhenNoWindows, forKey: .hideDockWhenNoWindows)
    }

    public static func detectSvn() -> String {
        let candidates = ["/opt/homebrew/bin/svn", "/usr/local/bin/svn", "/usr/bin/svn"]
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) } ?? "/opt/homebrew/bin/svn"
    }
}

public struct StatusFile: Codable, Equatable {
    public var roots: [String]
    public var scanned: [String]
    public var badges: [String: String]
    public var updatedAt: Date
    /// 带 svn:needs-lock 的路径。「加锁」菜单只对它们可用。
    public var needsLock: [String]
    /// 每个工作副本根下真正的改动条目数（不含向上汇总到父目录的角标）。
    public var changeCounts: [String: Int]
    /// 真正处于 unversioned 状态的原始路径（不含向上汇总的父目录），仅用于判断未跟踪目录内部的子文件。
    public var unversionedPaths: [String]

    public init(
        roots: [String] = [],
        scanned: [String] = [],
        badges: [String: String] = [:],
        updatedAt: Date = Date(),
        needsLock: [String] = [],
        changeCounts: [String: Int] = [:],
        unversionedPaths: [String] = []
    ) {
        self.roots = roots
        self.scanned = scanned
        self.badges = badges
        self.updatedAt = updatedAt
        self.needsLock = needsLock
        self.changeCounts = changeCounts
        self.unversionedPaths = unversionedPaths
    }

    private enum CodingKeys: String, CodingKey {
        case roots, scanned, badges, updatedAt, needsLock, changeCounts, unversionedPaths
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        roots = try c.decodeIfPresent([String].self, forKey: .roots) ?? []
        scanned = try c.decodeIfPresent([String].self, forKey: .scanned) ?? []
        badges = try c.decodeIfPresent([String: String].self, forKey: .badges) ?? [:]
        updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt) ?? Date()
        needsLock = try c.decodeIfPresent([String].self, forKey: .needsLock) ?? []
        changeCounts = try c.decodeIfPresent([String: Int].self, forKey: .changeCounts) ?? [:]
        unversionedPaths = try c.decodeIfPresent([String].self, forKey: .unversionedPaths) ?? []
    }

    public func changeCount(for root: String) -> Int {
        changeCounts[PathID.normalize(root)] ?? 0
    }

    public func isInsideUnversioned(_ path: String) -> Bool {
        let normalized = PathID.normalize(path)
        return unversionedPaths.contains { PathID.isInside(normalized, root: $0) }
    }

    public func requiresLock(_ path: String) -> Bool {
        needsLock.contains(PathID.normalize(path))
    }

    public func badge(for path: String) -> BadgeKind? {
        guard let raw = badges[PathID.normalize(path)] else { return nil }
        return BadgeKind(rawValue: raw)
    }

    /// 取生效角标：优先精确匹配；仅当位于真正的未跟踪目录内部时继承 unversioned，
    /// 绝不把父目录向上汇总出来的角标传染给干净的兄弟目录。
    public func effectiveBadge(for path: String) -> BadgeKind? {
        let path = PathID.normalize(path)
        if let raw = badges[path] { return BadgeKind(rawValue: raw) }
        if isInsideUnversioned(path) { return .unversioned }
        return nil
    }

    public func contains(_ path: String) -> Bool {
        PathID.longestRoot(for: path, roots: roots) != nil
    }

    public func isScanned(_ path: String) -> Bool {
        PathID.longestRoot(for: path, roots: scanned) != nil
    }
}

public enum SvnAction: String, Codable, CaseIterable {
    case update
    case updateToRevision
    case commit
    case add
    case undoAdd
    case revert
    case deleteVersioned
    case trashUnversioned
    case diffBase
    case diffTwo
    case info
    case changes
    case log
    case cleanup
    case refresh
    case copyURL
    case checkout
    case register
    case open
    // 复制 / 移动：先记下来源，再由「粘贴」落到目标目录
    case copy
    case move
    case paste
    // 加锁 / 解锁
    case lock
    case unlock
    // 稍后比较 / 与…比较
    case compareLater
    case compareWith
    // 文件操作扩展
    case rename
    case mkdir
    // 冲突解决
    case resolveWorking
    case resolveMine
    case resolveTheirs
    case resolveBase
    // 忽略与属性
    case ignoreName
    case ignoreExt
    case editIgnore
    case properties
    // 分支 / 切换 / 合并 / 重定位
    case switchURL
    case branch
    case merge
    case mergeinfo
    case relocate
    // 版本库浏览 / 导出 / 导入 / 本地建库
    case repoBrowser
    case exportWC
    case importDir
    case createRepo
    // 搁置项
    case shelve
    case manageShelves
    // 补丁
    case createPatch
    case applyPatch
    // 追溯 / 升级工作副本
    case blame
    case upgradeWC
}

public struct CommandInvocation: Equatable {
    public var action: SvnAction
    public var paths: [String]
    public var shift: Bool

    public init(action: SvnAction, paths: [String], shift: Bool = false) {
        self.action = action
        self.paths = paths
        self.shift = shift
    }
}

public struct MenuFlags: Equatable {
    public var inWorkingCopy = false
    public var unknown = false
    public var update = false
    public var updateToRevision = false
    public var commit = false
    public var add = false
    public var undoAdd = false
    public var revert = false
    public var deleteVersioned = false
    public var trashUnversioned = false
    public var diffBase = false
    public var diffTwo = false
    public var info = false
    public var changes = false
    public var log = false
    public var cleanup = false
    public var refresh = false
    public var copyURL = false
    public var copy = false
    public var move = false
    public var paste = false
    public var lock = false
    public var unlock = false
    public var compareLater = false
    public var compareWith = false
    public var rename = false
    public var mkdir = false
    public var resolve = false
    public var ignore = false
    public var properties = false
    public var switchURL = false
    public var branch = false
    public var merge = false
    public var mergeinfo = false
    public var relocate = false
    public var repoBrowser = false
    public var exportWC = false
    public var shelve = false
    public var manageShelves = false
    public var createPatch = false
    public var applyPatch = false
    public var blame = false
    public var upgradeWC = false
}

/// 复制/移动暂存区与「稍后比较」的基准文件。
/// 扩展与主程序是两个进程，必须落盘共享，否则菜单可用性与实际执行看到的不是同一份状态。
public struct ClipboardState: Codable, Equatable {
    public var paths: [String]
    public var isMove: Bool
    public var compareBase: String?

    public init(paths: [String] = [], isMove: Bool = false, compareBase: String? = nil) {
        self.paths = paths
        self.isMove = isMove
        self.compareBase = compareBase
    }
}

public enum VersionCompare {
    /// 语义化版本号比较，支持可选前缀 v（如 "v0.3.1" > "0.3.0"、"0.10.0" > "0.9.0"）。
    public static func isNewer(_ remote: String, than current: String) -> Bool {
        let r = parse(remote)
        let c = parse(current)
        let count = max(r.count, c.count)
        for i in 0..<count {
            let rv = i < r.count ? r[i] : 0
            let cv = i < c.count ? c[i] : 0
            if rv != cv { return rv > cv }
        }
        return false
    }

    private static func parse(_ raw: String) -> [Int] {
        let cleaned = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "^v", with: "", options: .regularExpression)
            .split(separator: "-").first.map(String.init) ?? ""
        return cleaned.split(separator: ".").map { Int($0) ?? 0 }
    }
}

