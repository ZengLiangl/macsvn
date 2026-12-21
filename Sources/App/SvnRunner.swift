import Darwin
import Foundation

struct SvnResult {
    var code: Int32
    var stdout: Data
    var stderr: Data
    var display: String
    var cancelled: Bool

    var stdoutText: String { String(data: stdout, encoding: .utf8) ?? "" }
    var stderrText: String { String(data: stderr, encoding: .utf8) ?? "" }
    var combinedText: String { stdoutText + stderrText }
}

final class SvnTask {
    private let lock = NSLock()
    private var process: Process?
    private var cancelled = false

    func cancel() {
        lock.lock()
        cancelled = true
        let proc = process
        lock.unlock()
        guard let proc else { return }
        proc.terminate()
        // svn 偶尔不响应 SIGTERM：宽限 3 秒后强杀，避免调用方 waitUntilExit 卡死。
        DispatchQueue.global().async {
            let deadline = Date().addingTimeInterval(3)
            while Date() < deadline, proc.isRunning {
                Thread.sleep(forTimeInterval: 0.05)
            }
            if proc.isRunning {
                kill(proc.processIdentifier, SIGKILL)
            }
        }
    }

    private static func safeDirectory(_ url: URL?) -> URL? {
        guard let url else { return nil }
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) {
            return isDir.boolValue ? url : url.deletingLastPathComponent()
        }
        return url.deletingLastPathComponent()
    }

    func run(exe: String, args: [String], cwd: URL?, onChunk: @escaping (String) -> Void) -> SvnResult {
        runPipes(exe: exe, args: args, cwd: Self.safeDirectory(cwd), onChunk: onChunk)
    }

    func runPty(exe: String, args: [String], cwd: URL?, username: String, password: String, onChunk: @escaping (String) -> Void) -> SvnResult {
        let cwd = Self.safeDirectory(cwd)
        let display = Self.display(exe: exe, args: args)
        var master: Int32 = 0
        var slave: Int32 = 0
        guard openpty(&master, &slave, nil, nil, nil) == 0 else {
            return SvnResult(code: 127, stdout: Data(), stderr: Data("无法打开终端来输入密码。请先在终端执行一次 svn info。".utf8), display: display, cancelled: false)
        }
        let flags = fcntl(master, F_GETFL)
        _ = fcntl(master, F_SETFL, flags | O_NONBLOCK)
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: exe)
        proc.arguments = args
        proc.currentDirectoryURL = cwd
        proc.environment = Self.childEnvironment()
        let slaveHandle = FileHandle(fileDescriptor: slave, closeOnDealloc: false)
        proc.standardInput = slaveHandle
        proc.standardOutput = slaveHandle
        proc.standardError = slaveHandle
        lock.lock()
        if cancelled {
            lock.unlock()
            close(master)
            close(slave)
            return SvnResult(code: -1, stdout: Data(), stderr: Data(), display: display, cancelled: true)
        }
        process = proc
        lock.unlock()
        do {
            try proc.run()
        } catch {
            close(master)
            close(slave)
            return SvnResult(code: 127, stdout: Data(), stderr: Data(error.localizedDescription.utf8), display: display, cancelled: false)
        }
        close(slave)
        var data = Data()
        let decoder = ChunkDecoder()
        var sentUser = username.isEmpty
        var sentPass = false
        while true {
            var buffer = [UInt8](repeating: 0, count: 4096)
            let count = read(master, &buffer, buffer.count)
            if count > 0 {
                let chunk = Data(buffer.prefix(count))
                data.append(chunk)
                let piece = decoder.decode(chunk)
                if !piece.isEmpty {
                    DispatchQueue.main.async { onChunk(piece) }
                }
                let text = String(data: data, encoding: .utf8) ?? ""
                if !sentUser, text.contains("Username:") {
                    write(master, (username + "\n"), &sentUser)
                }
                if !sentPass, text.contains("Password") {
                    _ = writeLine(master, password)
                    sentPass = true
                }
                if text.contains("(R)eject") || text.contains("(p)ermanently") {
                    _ = writeLine(master, "t")
                }
            } else if count == 0 {
                break
            } else if errno != EAGAIN {
                break
            }
            if !proc.isRunning {
                if count <= 0 { break }
            } else {
                Thread.sleep(forTimeInterval: 0.02)
            }
        }
        proc.waitUntilExit()
        close(master)
        _ = decoder.flush()
        let cancelled = proc.terminationReason == .uncaughtSignal
        return SvnResult(code: proc.terminationStatus, stdout: data, stderr: Data(), display: display, cancelled: cancelled)
    }

    private func write(_ fd: Int32, _ text: String, _ flag: inout Bool) {
        if writeLine(fd, text.replacingOccurrences(of: "\n", with: "")) {
            flag = true
        }
    }

    private func writeLine(_ fd: Int32, _ text: String) -> Bool {
        let line = text + "\n"
        return line.withCString { pointer in
            Darwin.write(fd, pointer, strlen(pointer)) > 0
        }
    }

    private func runPipes(exe: String, args: [String], cwd: URL?, onChunk: @escaping (String) -> Void) -> SvnResult {
        let display = Self.display(exe: exe, args: args)
        guard FileManager.default.isExecutableFile(atPath: exe) else {
            return SvnResult(code: 127, stdout: Data(), stderr: Data("找不到 svn：\(exe)".utf8), display: display, cancelled: false)
        }
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: exe)
        proc.arguments = args
        proc.currentDirectoryURL = cwd
        proc.environment = Self.childEnvironment()
        let out = Pipe()
        let err = Pipe()
        proc.standardOutput = out
        proc.standardError = err
        proc.standardInput = FileHandle.nullDevice
        lock.lock()
        if cancelled {
            lock.unlock()
            return SvnResult(code: -1, stdout: Data(), stderr: Data(), display: display, cancelled: true)
        }
        process = proc
        lock.unlock()
        do {
            try proc.run()
        } catch {
            return SvnResult(code: 127, stdout: Data(), stderr: Data("无法启动 svn：\(error.localizedDescription)".utf8), display: display, cancelled: false)
        }

        // 两条管道增量读取：长命令的输出实时进进度窗口。
        // 读端设为非阻塞，主进程退出后再给残余数据 0.5 秒收尾时间就关闭读端，
        // 不会因 svn 派生的子进程继承写端而永久阻塞（阻塞读 + readDataToEndOfFile 的问题）。
        let box = OutputBox()
        let decoder = ChunkDecoder()
        let group = DispatchGroup()
        for pipe in [out, err] {
            group.enter()
            DispatchQueue.global().async {
                var collected = Data()
                let fd = pipe.fileHandleForReading.fileDescriptor
                _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK)
                var buffer = [UInt8](repeating: 0, count: 65536)
                var drainDeadline: Date?
                while true {
                    let count = Darwin.read(fd, &buffer, buffer.count)
                    if count > 0 {
                        drainDeadline = nil
                        let chunk = Data(buffer.prefix(count))
                        collected.append(chunk)
                        if pipe === out {
                            let piece = decoder.decode(chunk)
                            if !piece.isEmpty {
                                DispatchQueue.main.async { onChunk(piece) }
                            }
                        }
                    } else if count == 0 {
                        break // EOF：所有写端都已关闭
                    } else if errno == EINTR {
                        continue
                    } else if errno == EAGAIN {
                        if proc.isRunning {
                            Thread.sleep(forTimeInterval: 0.02)
                            continue
                        }
                        let deadline = drainDeadline ?? Date().addingTimeInterval(0.5)
                        drainDeadline = deadline
                        if Date() < deadline {
                            Thread.sleep(forTimeInterval: 0.02)
                            continue
                        }
                        break // 主进程已退出且管道暂时无数据：放弃等待孙进程持有的写端
                    } else {
                        break
                    }
                }
                if pipe === out {
                    box.stdout = collected
                    let tail = decoder.flush()
                    if !tail.isEmpty {
                        DispatchQueue.main.async { onChunk(tail) }
                    }
                } else {
                    box.stderr = collected
                }
                group.leave()
            }
        }
        group.wait()
        proc.waitUntilExit()
        let cancelled = proc.terminationReason == .uncaughtSignal
        return SvnResult(
            code: proc.terminationStatus,
            stdout: box.stdout,
            stderr: box.stderr,
            display: display,
            cancelled: cancelled
        )
    }

    /// 子进程环境。
    ///
    /// svn 需要 UTF-8 locale 才能处理非 ASCII 路径：没有 LANG/LC_ALL 时，
    /// svn 按「本地编码」把参数转成 UTF-8，中文路径会被转坏，报
    ///   E155010 找不到节点，或 E000022 Can't convert string from native encoding
    /// 从访达启动的 app 不继承 shell 的 locale，所以必须显式补上。
    /// 用 C.UTF-8 而非 zh_CN.UTF-8：错误与提示保持英文，便于匹配
    /// "Username:" / "Password" 等交互提示。
    static func childEnvironment() -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        env["LC_ALL"] = "C.UTF-8"
        env["LANG"] = "C.UTF-8"
        return env
    }

    static func display(exe: String, args: [String]) -> String {
        ([exe] + args).map { part in
            part.contains(" ") ? "\"\(part)\"" : part
        }.joined(separator: " ")
    }
}

private final class OutputBox {
    var stdout = Data()
    var stderr = Data()
}

/// 跨 chunk 的增量 UTF-8 解码：多字节字符被拆在两个读块之间时也能正确还原，
// 避免逐块 String(data:encoding:) 在截断处整块丢字。
private final class ChunkDecoder {
    private var buffer = Data()

    /// 返回本次可安全解码的文本；被截断的多字节字符留在缓冲里等下一个 chunk。
    func decode(_ chunk: Data) -> String {
        buffer.append(chunk)
        guard let (text, remainder) = Self.takeValidPrefix(buffer) else { return "" }
        buffer = remainder
        return text
    }

    /// 流结束时冲出剩余缓冲。
    func flush() -> String {
        defer { buffer.removeAll() }
        return String(decoding: buffer, as: UTF8.self)
    }

    /// 取出最长的合法 UTF-8 前缀；剩余末尾可能是被截断的多字节字符。
    private static func takeValidPrefix(_ data: Data) -> (String, Data)? {
        if let text = String(data: data, encoding: .utf8) {
            return (text, Data())
        }
        for keep in 1...3 where keep < data.count {
            let head = data.prefix(data.count - keep)
            if let text = String(data: head, encoding: .utf8) {
                return (text, Data(data.suffix(keep)))
            }
        }
        if data.count <= 3 { return nil } // 太短且非法：可能是半个多字节字符，继续等
        // 不是合法 UTF-8 的字节流（如 GBK 输出）：容错转出，避免缓冲无限堆积
        return (String(decoding: data, as: UTF8.self), Data())
    }
}
