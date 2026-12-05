import Foundation

public enum DiffRowKind: Equatable {
    case equal
    case added
    case deleted
    case modified
}

public struct DiffRow: Equatable {
    public var kind: DiffRowKind
    public var leftNumber: Int?
    public var rightNumber: Int?
    public var leftText: String
    public var rightText: String

    public init(kind: DiffRowKind, leftNumber: Int?, rightNumber: Int?, leftText: String, rightText: String) {
        self.kind = kind
        self.leftNumber = leftNumber
        self.rightNumber = rightNumber
        self.leftText = leftText
        self.rightText = rightText
    }
}

public struct DiffResult: Equatable {
    public var rows: [DiffRow]
    public var addedCount: Int
    public var deletedCount: Int
    public var modifiedCount: Int

    public var hasChanges: Bool {
        addedCount > 0 || deletedCount > 0 || modifiedCount > 0
    }
}

public enum DiffEngine {
    /// 计算左右两份文本的行级并排差异，自动把相邻的删+增配对成 modified。
    public static func compute(left: String, right: String) -> DiffResult {
        let a = splitLines(left)
        let b = splitLines(right)

        // 超大文件降级为线性对比，避免 O(N*M) 内存占用
        if a.count * b.count > 4_000_000 {
            return linearFallback(a: a, b: b)
        }

        // 先裁剪首尾相同前缀与后缀，大幅缩小 DP 矩阵
        var prefix = 0
        let minLen = min(a.count, b.count)
        while prefix < minLen && a[prefix] == b[prefix] {
            prefix += 1
        }
        var suffix = 0
        while suffix < (minLen - prefix) && a[a.count - 1 - suffix] == b[b.count - 1 - suffix] {
            suffix += 1
        }

        let midA = Array(a[prefix..<(a.count - suffix)])
        let midB = Array(b[prefix..<(b.count - suffix)])

        var rows: [DiffRow] = []
        rows.reserveCapacity(max(a.count, b.count))

        for i in 0..<prefix {
            rows.append(DiffRow(kind: .equal, leftNumber: i + 1, rightNumber: i + 1, leftText: a[i], rightText: b[i]))
        }

        // LCS DP 表
        let n = midA.count
        let m = midB.count
        var dp = Array(repeating: Array(repeating: 0, count: m + 1), count: n + 1)
        if n > 0 && m > 0 {
            for i in stride(from: n - 1, through: 0, by: -1) {
                for j in stride(from: m - 1, through: 0, by: -1) {
                    if midA[i] == midB[j] {
                        dp[i][j] = dp[i + 1][j + 1] + 1
                    } else {
                        dp[i][j] = max(dp[i + 1][j], dp[i][j + 1])
                    }
                }
            }
        }

        // 回溯并把连续的删除+新增合并为 modified 行
        enum RawOp { case eq(Int, Int), del(Int), add(Int) }
        var ops: [RawOp] = []
        var i = 0, j = 0
        while i < n || j < m {
            if i < n && j < m && midA[i] == midB[j] {
                ops.append(.eq(prefix + i, prefix + j))
                i += 1; j += 1
            } else if i < n && (j == m || dp[i + 1][j] >= dp[i][j + 1]) {
                ops.append(.del(prefix + i))
                i += 1
            } else {
                ops.append(.add(prefix + j))
                j += 1
            }
        }

        var idx = 0
        while idx < ops.count {
            switch ops[idx] {
            case .eq(let li, let ri):
                rows.append(DiffRow(kind: .equal, leftNumber: li + 1, rightNumber: ri + 1, leftText: a[li], rightText: b[ri]))
                idx += 1
            case .del, .add:
                var dels: [Int] = []
                var adds: [Int] = []
                while idx < ops.count {
                    if case .del(let li) = ops[idx] { dels.append(li); idx += 1 }
                    else if case .add(let ri) = ops[idx] { adds.append(ri); idx += 1 }
                    else { break }
                }
                let paired = min(dels.count, adds.count)
                for k in 0..<paired {
                    rows.append(DiffRow(kind: .modified, leftNumber: dels[k] + 1, rightNumber: adds[k] + 1, leftText: a[dels[k]], rightText: b[adds[k]]))
                }
                if dels.count > paired {
                    for k in paired..<dels.count {
                        rows.append(DiffRow(kind: .deleted, leftNumber: dels[k] + 1, rightNumber: nil, leftText: a[dels[k]], rightText: ""))
                    }
                }
                if adds.count > paired {
                    for k in paired..<adds.count {
                        rows.append(DiffRow(kind: .added, leftNumber: nil, rightNumber: adds[k] + 1, leftText: "", rightText: b[adds[k]]))
                    }
                }
            }
        }

        for s in 0..<suffix {
            let li = a.count - suffix + s
            let ri = b.count - suffix + s
            rows.append(DiffRow(kind: .equal, leftNumber: li + 1, rightNumber: ri + 1, leftText: a[li], rightText: b[ri]))
        }

        return summarize(rows)
    }

    private static func linearFallback(a: [String], b: [String]) -> DiffResult {
        let count = max(a.count, b.count)
        var rows: [DiffRow] = []
        rows.reserveCapacity(count)
        for i in 0..<count {
            let l = i < a.count ? a[i] : nil
            let r = i < b.count ? b[i] : nil
            if let l, let r {
                rows.append(DiffRow(kind: l == r ? .equal : .modified, leftNumber: i + 1, rightNumber: i + 1, leftText: l, rightText: r))
            } else if let l {
                rows.append(DiffRow(kind: .deleted, leftNumber: i + 1, rightNumber: nil, leftText: l, rightText: ""))
            } else if let r {
                rows.append(DiffRow(kind: .added, leftNumber: nil, rightNumber: i + 1, leftText: "", rightText: r))
            }
        }
        return summarize(rows)
    }

    private static func summarize(_ rows: [DiffRow]) -> DiffResult {
        var added = 0, deleted = 0, modified = 0
        for r in rows {
            switch r.kind {
            case .added: added += 1
            case .deleted: deleted += 1
            case .modified: modified += 1
            case .equal: break
            }
        }
        return DiffResult(rows: rows, addedCount: added, deletedCount: deleted, modifiedCount: modified)
    }

    private static func splitLines(_ text: String) -> [String] {
        if text.isEmpty { return [] }
        return text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")
    }
}
