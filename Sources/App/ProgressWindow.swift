import AppKit

enum StatusColor {
    static func color(for item: String) -> NSColor {
        switch item {
        case "modified", "merged", "replaced": return .systemOrange
        case "added", "A": return .systemGreen
        case "deleted", "D": return .systemRed
        case "conflicted", "C", "obstructed", "incomplete": return .systemRed
        case "missing", "!": return .systemOrange
        case "unversioned", "?": return .systemBlue
        case "M", "U": return .systemOrange
        case "R": return .systemPurple
        default: return .secondaryLabelColor
        }
    }
}

final class ProgressWindow: NSWindowController, NSWindowDelegate {
    private let output = NSTextView()
    private let commandField = NSTextField(labelWithString: "")
    private let stopButton = NSButton(title: "停止", target: nil, action: nil)
    var onStop: (() -> Void)?
    private var command = ""

    convenience init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 660, height: 420),
            styleMask: [.titled, .closable, .resizable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = "正在执行"
        self.init(window: window)
        window.delegate = self
        let scroll = NSScrollView(frame: .zero)
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        scroll.translatesAutoresizingMaskIntoConstraints = false
        output.isEditable = false
        output.isSelectable = true
        output.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        output.autoresizingMask = [.width, .height]
        scroll.documentView = output
        commandField.font = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)
        commandField.textColor = .secondaryLabelColor
        commandField.lineBreakMode = .byTruncatingMiddle
        stopButton.target = self
        stopButton.action = #selector(stop)
        let copy = NSButton(title: "复制命令", target: self, action: #selector(copyCommand))
        let bar = NSStackView(views: [commandField, stopButton, copy])
        bar.orientation = .horizontal
        bar.spacing = 8
        commandField.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let root = NSStackView(views: [bar, scroll])
        root.orientation = .vertical
        root.spacing = 10
        root.edgeInsets = NSEdgeInsets(top: 12, left: 12, bottom: 12, right: 12)
        root.translatesAutoresizingMaskIntoConstraints = false
        window.contentView = root
        NSLayoutConstraint.activate([
            root.leadingAnchor.constraint(equalTo: window.contentView!.leadingAnchor),
            root.trailingAnchor.constraint(equalTo: window.contentView!.trailingAnchor),
            root.topAnchor.constraint(equalTo: window.contentView!.topAnchor),
            root.bottomAnchor.constraint(equalTo: window.contentView!.bottomAnchor),
            bar.widthAnchor.constraint(equalTo: root.widthAnchor, constant: -24),
            scroll.widthAnchor.constraint(equalTo: root.widthAnchor, constant: -24),
            scroll.heightAnchor.constraint(greaterThanOrEqualToConstant: 280)
        ])
    }

    func present(title: String, command: String) {
        (NSApp.delegate as? AppDelegate)?.ensureDockVisible()
        self.command = command
        window?.title = "\(title) — 正在执行"
        commandField.stringValue = command
        output.string = ""
        stopButton.isEnabled = true
        window?.center()
        showWindow(nil)
        window?.orderFrontRegardless()
        NSApp.activate(ignoringOtherApps: true)
    }

    func append(_ text: String) {
        output.string += text
        output.scrollToEndOfDocument(nil)
    }

    func finish(_ result: SvnResult) {
        stopButton.isEnabled = false
        window?.title = result.cancelled ? "已停止" : (result.code == 0 ? "完成" : "失败（退出码 \(result.code)）")
        if output.string.isEmpty {
            append(result.combinedText)
        }
    }

    @objc private func stop() { onStop?() }

    @objc private func copyCommand() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(command, forType: .string)
    }
}

enum Dialog {
    /// 从访达菜单触发时应用在后台，先激活应用并把弹窗居中在当前窗口或主屏幕，再运行模态。
    /// 注意：不能在 runModal() 之前调用 orderFrontRegardless()，否则 NSAlert 会在未完成
    /// 自动居中布局前就把窗口显示在屏幕最左侧 (x=0)。
    static func bringToFront(_ alert: NSAlert) {
        NSApp.activate(ignoringOtherApps: true)
        alert.layout()
        let win = alert.window
        win.level = .modalPanel
        if let parent = NSApp.keyWindow ?? NSApp.mainWindow, parent.isVisible {
            let pf = parent.frame
            let wf = win.frame
            let x = pf.midX - wf.width / 2
            let y = pf.midY - wf.height / 2 + 24
            win.setFrameOrigin(NSPoint(x: x, y: y))
        } else {
            win.center()
        }
    }

    @discardableResult
    static func info(_ title: String, _ message: String) -> Bool {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: "好")
        bringToFront(alert)
        alert.runModal()
        return true
    }

    static func confirm(_ title: String, _ message: String, ok: String) -> Bool {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: ok)
        alert.addButton(withTitle: "取消")
        bringToFront(alert)
        return alert.runModal() == .alertFirstButtonReturn
    }

    static func ask(_ title: String, _ message: String, value: String, placeholder: String = "") -> String? {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 320, height: 24))
        field.stringValue = value
        field.placeholderString = placeholder
        alert.accessoryView = field
        alert.addButton(withTitle: "确定")
        alert.addButton(withTitle: "取消")
        bringToFront(alert)
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        return field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func credentials(host: String, username: String) -> (user: String, password: String, save: Bool)? {
        let alert = NSAlert()
        alert.messageText = "需要登录版本库"
        alert.informativeText = host
        let user = NSTextField(frame: NSRect(x: 0, y: 56, width: 280, height: 24))
        user.stringValue = username
        user.placeholderString = "用户名"
        let password = NSSecureTextField(frame: NSRect(x: 0, y: 28, width: 280, height: 24))
        password.placeholderString = "密码"
        let save = NSButton(checkboxWithTitle: "记入系统钥匙串", target: nil, action: nil)
        save.state = .on
        save.frame = NSRect(x: 0, y: 0, width: 280, height: 24)
        let box = NSView(frame: NSRect(x: 0, y: 0, width: 280, height: 84))
        box.addSubview(user)
        box.addSubview(password)
        box.addSubview(save)
        alert.accessoryView = box
        alert.addButton(withTitle: "登录")
        alert.addButton(withTitle: "取消")
        bringToFront(alert)
        alert.window.initialFirstResponder = username.isEmpty ? user : password
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        return (user.stringValue, password.stringValue, save.state == .on)
    }

    static func cleanupOptions() -> (unversioned: Bool, ignored: Bool)? {
        let alert = NSAlert()
        alert.messageText = "清理工作副本"
        alert.informativeText = "默认仅解除工作副本锁并整理元数据。勾选下方选项将永久删除对应文件。"
        let unversioned = NSButton(checkboxWithTitle: "删除未版本化文件", target: nil, action: nil)
        let ignored = NSButton(checkboxWithTitle: "删除被忽略的文件", target: nil, action: nil)
        unversioned.frame = NSRect(x: 0, y: 24, width: 280, height: 22)
        ignored.frame = NSRect(x: 0, y: 0, width: 280, height: 22)
        let box = NSView(frame: NSRect(x: 0, y: 0, width: 280, height: 48))
        box.addSubview(unversioned)
        box.addSubview(ignored)
        alert.accessoryView = box
        alert.addButton(withTitle: "清理")
        alert.addButton(withTitle: "取消")
        bringToFront(alert)
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        return (unversioned.state == .on, ignored.state == .on)
    }

    static func savePatch(defaultName: String, content: String) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = defaultName.hasSuffix(".patch") ? defaultName : "\(defaultName).patch"
        panel.canCreateDirectories = true
        panel.prompt = "保存补丁"
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try content.write(to: url, atomically: true, encoding: .utf8)
            Dialog.info("补丁已保存", url.path)
        } catch {
            Dialog.info("保存失败", error.localizedDescription)
        }
    }
}
