import Foundation

/// 一条更新记录：svn 的动作字母 + 受影响路径。
public struct UpdateEntry: Equatable {
    /// 原始动作字母，如 U / G / A / D / C / UU。
    public var action: String
    public var path: String

    public init(action: String, path: String) {
        self.action = action
        self.path = path
    }

    /// 动作字母的中文说明，用于结果窗口展示。
    public var label: String {
        switch action {
        case "U", "UU", "UG": return "已更新"
        case "G", "GU": return "已合并"
        case "A": return "新增"
        case "D": return "删除"
        case "C": return "冲突"
        case "E": return "已替换"
        case "R": return "已替换"
        case "B": return "损坏"
        default: return action
        }
    }
}

public struct UpdateSummary: Equatable {
    /// 更新后（或已在）的修订版本号；取不到为 nil。
    public var revision: String?
    /// 没有任何改动，只是确认已是最新。
    public var upToDate: Bool
    /// 其它值得显示的行，如冲突汇总、跳过说明。
    public var notes: [String]
    public var entries: [UpdateEntry]

    public init(revision: String? = nil, upToDate: Bool = false, notes: [String] = [], entries: [UpdateEntry] = []) {
        self.revision = revision
        self.upToDate = upToDate
        self.notes = notes
        self.entries = entries
    }

    public var hasChanges: Bool { !entries.isEmpty }
}

/// 解析 `svn update` 的文本输出。
///
/// 实测格式：
///     Updating '.':
///     U    a.txt
///     A    c.txt
///     D    d/b.txt
///     Updated to revision 3.
/// 已是最新时只有：
///     Updating '.':
///     At revision 3.
public enum UpdateOutput {
    private static let actionLetters = Set("ADUGCERB".map { $0 })

    public static func parse(_ text: String, cwd: URL) -> UpdateSummary {
        var summary = UpdateSummary()
        for rawLine in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = String(rawLine).replacingOccurrences(of: "\r", with: "")
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { continue }

            if let revision = revisionNumber(from: trimmed) {
                summary.revision = revision
                if trimmed.lowercased().hasPrefix("at revision") {
                    summary.upToDate = true
                }
                continue
            }
            if trimmed.hasPrefix("Skipped ") || trimmed.hasPrefix("Summary of conflicts")
                || trimmed.hasPrefix("Tree conflict") || trimmed.hasPrefix("Text conflicts") {
                summary.notes.append(trimmed)
                continue
            }
            if let entry = parseEntryLine(trimmed, cwd: cwd) {
                summary.entries.append(entry)
            }
        }
        if summary.entries.isEmpty { summary.upToDate = summary.upToDate || summary.revision != nil }
        return summary
    }

    public static func parseEntryLine(_ rawLine: String, cwd: URL) -> UpdateEntry? {
        let trimmed = rawLine.replacingOccurrences(of: "\r", with: "")
            .trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }
        if revisionNumber(from: trimmed) != nil { return nil }
        if trimmed.hasPrefix("Updating ")
            || trimmed.hasPrefix("Fetching ")
            || trimmed.hasPrefix("External")
            || trimmed.hasPrefix("Restored ")
            || trimmed.hasPrefix("Skipped ")
            || trimmed.hasPrefix("Summary of conflicts")
            || trimmed.hasPrefix("Tree conflict")
            || trimmed.hasPrefix("Text conflicts") {
            return nil
        }
        return entry(from: trimmed, cwd: cwd)
    }

    private static func revisionNumber(from line: String) -> String? {
        // "Updated to revision 3." / "At revision 3." / "Updated to revision 3 (…)."
        for marker in ["Updated to revision ", "At revision "] {
            if let range = line.range(of: marker) {
                let rest = line[range.upperBound...]
                let digits = rest.prefix { $0.isNumber }
                return digits.isEmpty ? nil : String(digits)
            }
        }
        return nil
    }

    private static func entry(from line: String, cwd: URL) -> UpdateEntry? {
        // 动作字母在前，随后是若干空格，再是路径
        let scalars = Array(line)
        var index = 0
        while index < scalars.count, scalars[index] != " " {
            index += 1
        }
        guard index > 0, index <= 4 else { return nil }
        let token = String(scalars[0..<index])
        guard token.allSatisfy({ actionLetters.contains($0) }) else { return nil }

        let rest = String(scalars[index...]).trimmingCharacters(in: .whitespaces)
        guard !rest.isEmpty else { return nil }
        // 目录类的展示为 "path/'…'"，不影响解析
        return UpdateEntry(action: token, path: PathID.resolve(rest, cwd: cwd))
    }
}

/// 增量解析 `svn update` 的流式输出，支持按任意 chunk 边界切分。
public struct UpdateStreamParser {
    private let cwd: URL
    private var pending = ""

    public init(cwd: URL) {
        self.cwd = cwd
    }

    public mutating func reset() {
        pending = ""
    }

    public mutating func append(_ chunk: String) -> [UpdateEntry] {
        pending += chunk
        var parsed: [UpdateEntry] = []
        while let newline = pending.firstIndex(of: "\n") {
            let line = String(pending[..<newline])
            pending.removeSubrange(...newline)
            if let entry = UpdateOutput.parseEntryLine(line, cwd: cwd) {
                parsed.append(entry)
            }
        }
        return parsed
    }

    public mutating func flush() -> [UpdateEntry] {
        let tail = pending
        pending = ""
        guard let entry = UpdateOutput.parseEntryLine(tail, cwd: cwd) else { return [] }
        return [entry]
    }
}

/// 解析 `svn commit` 的输出，取出新修订号。
public enum CommitOutput {
    public static func revision(from text: String) -> String? {
        guard let range = text.range(of: "Committed revision ") else { return nil }
        let digits = text[range.upperBound...].prefix { $0.isNumber }
        return digits.isEmpty ? nil : String(digits)
    }

    /// 解析 `svn add --parents` 输出，将顺带纳入版本控制的祖先目录并入待提交列表，
    /// 避免稀疏检出场景下仅传子路径导致 `svn commit` 报 E200009。
    public static func mergeAddedAncestors(chosen: [String], addOutput: String, cwd: URL) -> [String] {
        var result: [String] = []
        var seen: Set<String> = []
        for path in chosen {
            let normalized = PathID.normalize(path)
            if seen.insert(normalized).inserted {
                result.append(normalized)
            }
        }
        var ancestors: [String] = []
        var ancestorSeen: Set<String> = []
        for rawLine in addOutput.split(separator: "\n", omittingEmptySubsequences: true) {
            let line = String(rawLine).replacingOccurrences(of: "\r", with: "")
            let trimmed = line.drop { $0 == " " || $0 == "\t" }
            guard trimmed.hasPrefix("A ") || trimmed.hasPrefix("A\t") else { continue }
            let rest = trimmed.dropFirst().drop { $0 == " " || $0 == "\t" }
            guard !rest.isEmpty else { continue }
            let added = PathID.resolve(String(rest), cwd: cwd)
            guard !seen.contains(added), !ancestorSeen.contains(added) else { continue }
            let isStrictAncestor = result.contains { target in
                target != added && PathID.isInside(target, root: added)
            }
            if isStrictAncestor {
                ancestorSeen.insert(added)
                ancestors.append(added)
            }
        }
        ancestors.sort { $0.count < $1.count }
        return ancestors + result
    }
}

/// 描述一次提交对话框的目标目录、相对路径基准以及顶部展示的 URL。
public struct CommitTarget: Equatable {
    public var targetPath: String
    public var displayBasePath: String
    public var commitToURL: String

    public init(targetPath: String, displayBasePath: String, commitToURL: String) {
        self.targetPath = targetPath
        self.displayBasePath = displayBasePath
        self.commitToURL = commitToURL
    }

    public static func resolve(
        paths: [String],
        wcRoot: String,
        wcURL: String,
        entries: [StatusEntry],
        isDirectory: (String) -> Bool
    ) -> CommitTarget {
        let normalizedRoot = PathID.normalize(wcRoot)
        let normalizedPaths = paths.map(PathID.normalize)

        let rawTarget: String
        if normalizedPaths.isEmpty {
            rawTarget = normalizedRoot
        } else if normalizedPaths.count == 1 {
            let only = normalizedPaths[0]
            rawTarget = isDirectory(only)
                ? only
                : URL(fileURLWithPath: only).deletingLastPathComponent().path
        } else {
            let dirs = normalizedPaths.map { path in
                isDirectory(path) ? path : URL(fileURLWithPath: path).deletingLastPathComponent().path
            }
            rawTarget = commonAncestor(of: dirs) ?? normalizedRoot
        }

        let targetPath = PathID.isInside(rawTarget, root: normalizedRoot)
            ? PathID.normalize(rawTarget)
            : normalizedRoot

        var displayBasePath = targetPath
        if targetPath != normalizedRoot,
           entries.contains(where: { PathID.normalize($0.path) == targetPath }) {
            let parent = PathID.normalize(URL(fileURLWithPath: targetPath).deletingLastPathComponent().path)
            displayBasePath = PathID.isInside(parent, root: normalizedRoot) ? parent : normalizedRoot
        }

        let decodedRootURL = URLDisplay.decode(wcURL).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let commitToURL: String
        if decodedRootURL.isEmpty {
            commitToURL = ""
        } else if targetPath == normalizedRoot {
            commitToURL = decodedRootURL
        } else if targetPath.hasPrefix(normalizedRoot + "/") {
            let rel = String(targetPath.dropFirst(normalizedRoot.count + 1))
            commitToURL = "\(decodedRootURL)/\(rel)"
        } else {
            commitToURL = decodedRootURL
        }

        return CommitTarget(
            targetPath: targetPath,
            displayBasePath: displayBasePath,
            commitToURL: commitToURL
        )
    }

    public func relativePath(for path: String) -> String {
        let normalized = PathID.normalize(path)
        if normalized == displayBasePath { return "." }
        let prefix = displayBasePath + "/"
        if normalized.hasPrefix(prefix) {
            return String(normalized.dropFirst(prefix.count))
        }
        return normalized
    }

    private static func commonAncestor(of paths: [String]) -> String? {
        guard let first = paths.first else { return nil }
        var prefix = URL(fileURLWithPath: first).pathComponents
        for path in paths.dropFirst() {
            let components = URL(fileURLWithPath: path).pathComponents
            var match = 0
            while match < prefix.count && match < components.count && prefix[match] == components[match] {
                match += 1
            }
            prefix = Array(prefix.prefix(match))
            if prefix.isEmpty { return nil }
        }
        return PathID.normalize(NSString.path(withComponents: prefix))
    }
}
