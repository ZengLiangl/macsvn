import Foundation
import SvnCore

func check(_ condition: Bool, _ message: String) {
    if !condition {
        fputs("失败: \(message)\n", stderr)
        exit(1)
    }
}

let xml = """
<?xml version="1.0" encoding="UTF-8"?>
<status>
<target path="/wc">
<entry path="/wc/sub/a.txt">
<wc-status item="modified" revision="3" props="none"></wc-status>
</entry>
<entry path="/wc/new.txt">
<wc-status item="unversioned" props="none"></wc-status>
</entry>
</target>
</status>
"""
let entries = SvnXML.parseStatus(xml, cwd: URL(fileURLWithPath: "/wc"))
check(entries.count == 2, "status count")
let badges = BadgeMap.make(entries: entries, root: "/wc")
check(badges["/wc/sub/a.txt"] == "modified", "file badge")
check(badges["/wc/sub"] == "modified", "parent badge")
check(badges["/wc"] == "modified", "root badge")
check(badges["/wc/new.txt"] == "unversioned", "unversioned")

let infoXML = """
<info><entry path="/wc" revision="3" kind="dir">
<url>https://svn.example.com/repo/trunk</url>
<relative-url>^/trunk</relative-url>
<repository><root>https://svn.example.com/repo</root></repository>
<wc-info><wcroot-abspath>/wc</wcroot-abspath><schedule>normal</schedule><depth>infinity</depth></wc-info>
</entry></info>
"""
guard let info = SvnXML.parseInfo(infoXML) else { check(false, "info"); exit(1) }
check(info.url == "https://svn.example.com/repo/trunk", "url")
check(info.repositoryRoot == "https://svn.example.com/repo", "root")
check(info.wcRoot == "/wc", "wcroot")
check(info.revision == "3", "revision")

let logXML = """
<log><logentry revision="3"><author>ann</author><date>2020-01-01T00:00:00.000000Z</date>
<paths><path action="M" kind="file">/trunk/a.txt</path></paths><msg>hello</msg></logentry></log>
"""
let log = SvnXML.parseLog(logXML)
check(log.count == 1 && log[0].message == "hello" && log[0].paths == ["M /trunk/a.txt"], "log")

let invocation = CommandInvocation(action: .commit, paths: ["/版本/APP版本", "/tmp/a"], shift: true)
guard let url = CommandURLCodec.encode(invocation) else { check(false, "url"); exit(1) }
check(CommandURLCodec.decode(url) == invocation, "url roundtrip")

var status = StatusFile(roots: ["/wc"], scanned: ["/wc"], badges: [:])
let clean = MenuPolicy.flags(paths: ["/wc/a.txt"], status: status)
check(clean.inWorkingCopy && clean.commit && !clean.shelve && !clean.createPatch && clean.update && clean.deleteVersioned, "clean menu")
status.badges["/wc/a.txt"] = BadgeKind.modified.rawValue
let dirty = MenuPolicy.flags(paths: ["/wc/a.txt"], status: status)
check(dirty.commit && dirty.diffBase && !dirty.add, "dirty menu")
check(!MenuPolicy.flags(paths: ["/other"], status: status).inWorkingCopy, "outside")
check(RevisionInput.isValid("12") && RevisionInput.isValid("{2024-01-01}"), "revision ok")
check(!RevisionInput.isValid("HEAD") && !RevisionInput.isValid(""), "revision bad")

// 乱码还原：GBK 字节被当成 Latin-1 存进库的历史提交说明
check(TextRepair.repairMojibake("·¢²¼SQLÎÄ¼þ hk.sql") == "发布SQL文件 hk.sql", "mojibake repair")
check(TextRepair.repairMojibake("¸üÐÂSQLÎÄ¼þ ecp.sql") == "更新SQL文件 ecp.sql", "mojibake repair 2")
check(TextRepair.repairMojibake("ÖÐÎÄ") == "中文", "mojibake repair cjk")
// 正常文本必须原样保留，不能被误改
for safe in ["更新版本号", "1", "release 1.2.3", "修复 bug", "", "工作交接目录"] {
    check(TextRepair.repairMojibake(safe) == safe, "must keep: \(safe)")
}
for latin in ["Résumé", "Grüße", "Ångström", "naïve café", "Español", "£100"] {
    check(TextRepair.repairMojibake(latin) == latin, "must keep latin: \(latin)")
}
// ---- 文档要求：菜单可用性规则 ----
let wcStatus = StatusFile(
    roots: ["/wc"], scanned: ["/wc"],
    badges: [
        "/wc/mod.txt": "modified",
        "/wc/add.txt": "added",
        "/wc/del.txt": "deleted",
        "/wc/new.txt": "unversioned",
        "/wc/plain.txt": ""
    ],
    needsLock: ["/wc/plain.txt"]
)

// 提交：工作副本内始终可用（支持打开后直接勾选未版本化文件）
check(MenuPolicy.flags(paths: ["/wc/mod.txt"], status: wcStatus).commit, "commit on modified")
check(MenuPolicy.flags(paths: ["/wc/add.txt"], status: wcStatus).commit, "commit on added")
check(MenuPolicy.flags(paths: ["/wc/del.txt"], status: wcStatus).commit, "commit on deleted")
check(MenuPolicy.flags(paths: ["/wc/plain.txt"], status: wcStatus).commit, "commit available on clean wc path")
check(MenuPolicy.flags(paths: ["/wc/new.txt"], status: wcStatus).commit, "commit available on unversioned wc path")
check(!MenuPolicy.flags(paths: ["/outside"], status: wcStatus).commit, "no commit outside wc")

// 更新：受版本控制即可
check(MenuPolicy.flags(paths: ["/wc/plain.txt"], status: wcStatus).update, "update in wc")
check(!MenuPolicy.flags(paths: ["/outside"], status: wcStatus).update, "no update outside")

// 比较
check(MenuPolicy.flags(paths: ["/wc/mod.txt", "/wc/add.txt"], status: wcStatus).diffTwo, "diff two")
check(MenuPolicy.flags(paths: ["/wc/mod.txt"], status: wcStatus).diffBase, "diff base on modified")
check(!MenuPolicy.flags(paths: ["/wc/plain.txt"], status: wcStatus).diffBase, "no diff base on clean")

// 稍后比较 → 与…比较
let marked = MenuPolicy.flags(paths: ["/wc/plain.txt"], status: wcStatus)
check(marked.compareLater, "compare later available")
let withBase = MenuPolicy.flags(
    paths: ["/wc/mod.txt"],
    status: wcStatus,
    clipboard: ClipboardState(compareBase: "/wc/plain.txt")
)
check(withBase.compareWith, "compare with after later")
let sameBase = MenuPolicy.flags(
    paths: ["/wc/plain.txt"],
    status: wcStatus,
    clipboard: ClipboardState(compareBase: "/wc/plain.txt")
)
check(!sameBase.compareWith, "no compare with itself")

// 粘贴：复制后可用，且目标不能是来源本身
let emptyClip = MenuPolicy.flags(paths: ["/wc/plain.txt"], status: wcStatus)
check(!emptyClip.paste, "no paste without clipboard")
let copied = ClipboardState(paths: ["/wc/mod.txt"], isMove: false)
check(MenuPolicy.flags(paths: ["/wc/plain.txt"], status: wcStatus, clipboard: copied).paste, "paste after copy")
check(!MenuPolicy.flags(paths: ["/wc/mod.txt"], status: wcStatus, clipboard: copied).paste, "no paste onto source")

// 加锁：只有带 svn:needs-lock 的文件可用
check(MenuPolicy.flags(paths: ["/wc/plain.txt"], status: wcStatus).lock, "lock needs-lock file")
check(!MenuPolicy.flags(paths: ["/wc/mod.txt"], status: wcStatus).lock, "no lock without needs-lock")

// 设置：主菜单提升与路径选择按命令生效
var settings = AppSettings.detected
settings.promotedActions = ["commit", "paste"]
check(settings.promotes(.commit) && settings.promotes(.paste), "promote settings")
check(!settings.promotes(.update), "promote off")
settings.confirmCommands = ["lock"]
check(settings.asksForPaths(.lock) && !settings.asksForPaths(.add), "path pick settings")

// 旧配置迁移：promoteCommitAndUpdate 应转成 提交+更新
let legacyJSON = """
{"svnPath":"/usr/bin/svn","promoteCommitAndUpdate":true,"toolbarUsesSelection":false,
 "externalDiffTool":"","commitMessageHistory":[],"confirmCommands":["add"]}
"""
let migrated = try! JSONDecoder().decode(AppSettings.self, from: Data(legacyJSON.utf8))
check(migrated.promotedActions.sorted() == ["commit", "update"], "legacy migration")
check(migrated.confirmCommands == ["add"], "legacy confirm kept")

// 更新输出解析
let updateText = """
Updating '.':
U    a.txt
A    c.txt
D    d/b.txt
Updated to revision 3.
"""
let summary = UpdateOutput.parse(updateText, cwd: URL(fileURLWithPath: "/wc"))
check(summary.revision == "3", "update revision")
check(summary.entries.count == 3, "update entry count")
check(summary.entries.map(\.action) == ["U", "A", "D"], "update actions")
check(summary.entries[0].label == "已更新", "label U")
check(summary.entries[1].label == "新增", "label A")
check(summary.entries[2].label == "删除", "label D")
check(summary.entries[0].path == "/wc/a.txt", "path resolve")
check(summary.hasChanges, "has changes")
check(!summary.upToDate, "not up to date")

// 已是最新
let upToDate = """
Updating '.':
At revision 7.
"""
let fresh = UpdateOutput.parse(upToDate, cwd: URL(fileURLWithPath: "/wc"))
check(fresh.revision == "7", "up-to-date revision")
check(fresh.entries.isEmpty && fresh.upToDate, "up to date flag")

// 冲突行也算改动
let conflict = """
Updating '.':
   C   a.txt
Updated to revision 9.
"""
let conflicted = UpdateOutput.parse(conflict, cwd: URL(fileURLWithPath: "/wc"))
check(conflicted.entries.first?.label == "冲突", "conflict label")

// 流式更新解析（跨 chunk 行边界与中文路径）
var stream = UpdateStreamParser(cwd: URL(fileURLWithPath: "/wc"))
check(stream.append("Updating '.':\nU    文档/测").isEmpty, "stream waits for newline")
let s1 = stream.append("试.docx\nA    新增.txt\nAt revision 12.\n")
check(s1.count == 2, "stream emitted 2 entries")
check(s1[0] == UpdateEntry(action: "U", path: "/wc/文档/测试.docx"), "stream chinese path")
check(s1[1] == UpdateEntry(action: "A", path: "/wc/新增.txt"), "stream second entry")
check(stream.append("D    tail.txt").isEmpty, "stream buffers trailing line")
let sFlush = stream.flush()
check(sFlush == [UpdateEntry(action: "D", path: "/wc/tail.txt")], "stream flush parses trailing line")
_ = stream.append("U    discard.txt")
stream.reset()
check(stream.flush().isEmpty, "stream reset clears pending buffer")

// 提交输出解析
check(CommitOutput.revision(from: "Sending a.txt\nCommitted revision 12068.") == "12068", "commit revision")
check(CommitOutput.revision(from: "nothing to commit") == nil, "commit no revision")

// 默认交互：命令都放在子菜单（主菜单提升未经验证，默认关闭）；只有删除先问路径
let defaults = AppSettings.detected
check(defaults.promotedActions.isEmpty, "default no promotion")
check(!defaults.promotes(.commit), "commit stays in submenu by default")
check(defaults.asksForPaths(.deleteVersioned), "delete asks paths")
check(!defaults.asksForPaths(.add) && !defaults.asksForPaths(.revert), "add/revert no picker by default")
check(defaults.showMenuBarItem, "menu bar resident on by default")

// ---- 新增核心解析器与 Diff 引擎校验 ----
let diffRes = DiffEngine.compute(left: "a\nb\nc\nd", right: "a\nB\nc\ne\nf")
check(diffRes.hasChanges, "diff has changes")
check(diffRes.modifiedCount == 2, "diff modified count")
check(diffRes.addedCount == 1, "diff added count")
check(diffRes.deletedCount == 0, "diff deleted count")

let propXML = """
<properties><target path="/wc">
<property name="svn:ignore">*.log\nbuild/\n</property>
<property name="svn:eol-style">LF</property>
</target></properties>
"""
let props = SvnXML.parseProperties(propXML)
check(props.count == 2 && props[0].name == "svn:ignore" && props[1].value == "LF", "properties xml")

let listXML = """
<lists><list path="https://svn.example.com/repo">
<entry kind="file"><name>README.md</name><size>128</size><commit revision="10"><author>alice</author><date>2026-01-01T10:00:00Z</date></commit></entry>
<entry kind="dir"><name>trunk</name><commit revision="12"><author>bob</author><date>2026-01-02T10:00:00Z</date></commit></entry>
</list></lists>
"""
let listEntries = SvnXML.parseList(listXML)
check(listEntries.count == 2 && listEntries[0].isDirectory && listEntries[0].name == "trunk", "list dirs first")
check(listEntries[1].name == "README.md" && listEntries[1].size == 128, "list file size")

let blameXML = """
<blame><target path="a.txt">
<entry line-number="1"><commit revision="5"><author>alice</author><date>2026-01-01T00:00:00Z</date></commit></entry>
<entry line-number="2"><commit revision="8"><author>bob</author><date>2026-01-02T00:00:00Z</date></commit></entry>
</target></blame>
"""
let blameLines = SvnXML.parseBlame(blameXML, content: "first line\nsecond line")
check(blameLines.count == 2 && blameLines[0].author == "alice" && blameLines[1].content == "second line", "blame parse")

let shelves = SvnXML.parseShelves("wip-ui  2 mins ago\n  1 path modified\nfix-auth  1 hour ago\n")
check(shelves.count == 2 && shelves[0].name == "wip-ui" && shelves[1].name == "fix-auth", "shelf list parse")

check(StatusLabels.chinese(for: "modified") == "已修改" && StatusLabels.chinese(for: "conflicted") == "有冲突" && StatusLabels.chinese(for: "unversioned") == "未版本化", "chinese status")
let modFlags = MenuPolicy.flags(paths: ["/wc/mod.txt"], status: wcStatus)
check(modFlags.rename && modFlags.properties && modFlags.branch && modFlags.shelve && modFlags.createPatch && modFlags.blame, "extended flags on modified")
let unvFlags = MenuPolicy.flags(paths: ["/wc/new.txt"], status: wcStatus)
check(unvFlags.ignore && unvFlags.commit && !unvFlags.shelve && !unvFlags.createPatch && !unvFlags.rename && !unvFlags.blame, "extended flags on unversioned")

// svn add --parents 祖先目录合并校验
let plainAddMerged = CommitOutput.mergeAddedAncestors(
    chosen: ["/wc/a.docx"],
    addOutput: "A         /wc/a.docx\n",
    cwd: URL(fileURLWithPath: "/wc")
)
check(plainAddMerged == ["/wc/a.docx"], "plain add does not duplicate")
let parentAddMerged = CommitOutput.mergeAddedAncestors(
    chosen: ["/wc/sub/nested/a.docx"],
    addOutput: """
    A         sub
    A         sub/nested
    A         sub/nested/a.docx
    A         other/unrelated.txt
    """,
    cwd: URL(fileURLWithPath: "/wc")
)
check(parentAddMerged == ["/wc/sub", "/wc/sub/nested", "/wc/sub/nested/a.docx"], "parents prepended shallowest first")

// CommitTarget 校验
let subTarget = CommitTarget.resolve(
    paths: ["/wc/doc/202612"],
    wcRoot: "/wc",
    wcURL: "http://svn.example.com/repo/trunk/%E6%96%87%E6%A1%A3",
    entries: [StatusEntry(path: "/wc/doc/202612/a.docx", item: "unversioned", badge: .unversioned)],
    isDirectory: { $0 == "/wc/doc/202612" }
)
check(subTarget.targetPath == "/wc/doc/202612", "sub target path")
check(subTarget.displayBasePath == "/wc/doc/202612", "sub display base")
check(subTarget.commitToURL == "http://svn.example.com/repo/trunk/文档/doc/202612", "sub decoded commit url")
check(subTarget.relativePath(for: "/wc/doc/202612/a.docx") == "a.docx", "sub relative path")

let singleFileTarget = CommitTarget.resolve(
    paths: ["/wc/doc/202612/a.docx"],
    wcRoot: "/wc",
    wcURL: "http://svn.example.com/repo/trunk",
    entries: [StatusEntry(path: "/wc/doc/202612/a.docx", item: "unversioned", badge: .unversioned)],
    isDirectory: { _ in false }
)
check(singleFileTarget.targetPath == "/wc/doc/202612", "single file uses parent dir")
check(singleFileTarget.commitToURL == "http://svn.example.com/repo/trunk/doc/202612", "single file url")

let unvDirTarget = CommitTarget.resolve(
    paths: ["/wc/doc/newdir"],
    wcRoot: "/wc",
    wcURL: "http://svn.example.com/repo/trunk",
    entries: [StatusEntry(path: "/wc/doc/newdir", item: "unversioned", badge: .unversioned)],
    isDirectory: { $0 == "/wc/doc/newdir" }
)
check(unvDirTarget.displayBasePath == "/wc/doc", "unversioned dir steps up display base")
check(unvDirTarget.relativePath(for: "/wc/doc/newdir") == "newdir", "unversioned dir displays folder name")

// 回归校验：父目录向上汇总的角标绝不能向下传染给干净的兄弟目录
let rolledStatus = StatusFile(
    roots: ["/wc"],
    scanned: ["/wc"],
    badges: [
        "/wc": "unversioned",
        "/wc/doc": "unversioned",
        "/wc/doc/newdir": "unversioned"
    ],
    unversionedPaths: ["/wc/doc/newdir"]
)
check(rolledStatus.effectiveBadge(for: "/wc/doc/clean-sibling") == nil, "clean sibling must not inherit parent badge")
check(rolledStatus.effectiveBadge(for: "/wc/doc/newdir/child.txt") == .unversioned, "child inside unversioned dir inherits unversioned")
// 回归校验：包含未跟踪子项的已版本化父目录，日志与复制 URL 必须可用，且不能当作未版本化目录丢进废纸篓
let parentFlags = MenuPolicy.flags(paths: ["/wc/doc"], status: rolledStatus)
check(parentFlags.log && parentFlags.copyURL && parentFlags.deleteVersioned && !parentFlags.trashUnversioned, "versioned parent with unversioned child keeps log/copyURL")
let newDirFlags = MenuPolicy.flags(paths: ["/wc/doc/newdir"], status: rolledStatus)
check(!newDirFlags.log && !newDirFlags.copyURL && newDirFlags.trashUnversioned, "truly unversioned dir disables log/copyURL")

// 语义版本号比较校验
check(VersionCompare.isNewer("v0.3.1", than: "0.3.0"), "patch bump")
check(VersionCompare.isNewer("0.10.0", than: "0.9.9"), "numeric minor bump")
check(VersionCompare.isNewer("1.0.0", than: "0.9.9"), "major bump")
check(!VersionCompare.isNewer("v0.3.0", than: "0.3.0"), "same version")
check(!VersionCompare.isNewer("0.2.9", than: "0.3.0"), "older version")

// 中文 URL 反编码与命令行安全编码校验
let encodedURL = "http://172.19.100.202/svn/acquiring/trunk/doc/SAAS-EU/2026%E5%B9%B4/202612/20261207%E7%89%88%E6%9C%AC/%E6%B5%8B%E8%AF%95%E7%94%A8%E4%BE%8B"
let decodedURL = "http://172.19.100.202/svn/acquiring/trunk/doc/SAAS-EU/2026年/202612/20261207版本/测试用例"
check(URLDisplay.decode(encodedURL) == decodedURL, "url decode chinese")
check(URLDisplay.encodeForSvn(decodedURL) == encodedURL, "url encode chinese")
check(URLDisplay.encodeForSvn(encodedURL) == encodedURL, "url encode no double-encoding")

print("core checks passed")
