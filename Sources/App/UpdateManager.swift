import AppKit

struct GitHubRelease: Decodable {
    struct Asset: Decodable {
        let name: String
        let browserDownloadURL: String
        let size: Int64

        enum CodingKeys: String, CodingKey {
            case name
            case browserDownloadURL = "browser_download_url"
            case size
        }
    }

    let tagName: String
    let name: String?
    let body: String?
    let htmlURL: String
    let assets: [Asset]

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case name
        case body
        case htmlURL = "html_url"
        case assets
    }
}

enum AppVersionInfo {
    static let githubRepo = "ZengLiangl/macsvn"
    static var repoURL: String { "https://github.com/\(githubRepo)" }
    static var latestReleaseAPI: String { "https://api.github.com/repos/\(githubRepo)/releases/latest" }

    static var shortVersion: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "0.3.0"
    }

    static var buildNumber: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String) ?? "1"
    }

    static var arch: String {
        #if arch(arm64)
        return "arm64"
        #else
        return "x86_64"
        #endif
    }

    static var archDisplayName: String {
        arch == "arm64" ? "Apple Silicon (arm64)" : "Intel (x86_64)"
    }

    static var fullDisplay: String {
        "v\(shortVersion) (Build \(buildNumber))"
    }
}

final class UpdateManager: NSObject {
    static let shared = UpdateManager()

    private var isChecking = false
    private var updateWindow: UpdateDownloadWindow?

    func checkForUpdates(manual: Bool, statusCallback: ((String) -> Void)? = nil) {
        guard !isChecking else { return }
        guard let url = URL(string: AppVersionInfo.latestReleaseAPI) else { return }
        isChecking = true
        statusCallback?("正在检查更新…")

        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("macsvn/\(AppVersionInfo.shortVersion)", forHTTPHeaderField: "User-Agent")

        URLSession.shared.dataTask(with: request) { [weak self] data, response, error in
            DispatchQueue.main.async {
                guard let self else { return }
                self.isChecking = false

                if let error {
                    let msg = "检查更新失败：\(error.localizedDescription)"
                    statusCallback?(msg)
                    if manual { Dialog.info("检查更新失败", error.localizedDescription) }
                    return
                }

                if let http = response as? HTTPURLResponse, http.statusCode == 404 {
                    statusCallback?("当前已是最新版本（v\(AppVersionInfo.shortVersion)）")
                    if manual {
                        Dialog.info("检查更新", "当前版本 v\(AppVersionInfo.shortVersion) 已是最新（仓库暂未发布正式 Release）。")
                    }
                    return
                }

                guard let data, let release = try? JSONDecoder().decode(GitHubRelease.self, from: data) else {
                    statusCallback?("检查更新失败：无法解析发布信息")
                    if manual { Dialog.info("检查更新失败", "无法解析 GitHub Release 信息，请稍后重试。") }
                    return
                }

                let remoteVersion = release.tagName.trimmingCharacters(in: .whitespacesAndNewlines)
                if VersionCompare.isNewer(remoteVersion, than: AppVersionInfo.shortVersion) {
                    statusCallback?("发现新版本 \(remoteVersion)")
                    let asset = Self.pickAsset(from: release.assets)
                    self.presentUpdateWindow(release: release, asset: asset)
                } else {
                    statusCallback?("已是最新版本（v\(AppVersionInfo.shortVersion)）")
                    if manual {
                        Dialog.info("已是最新版本", "当前 macsvn \(AppVersionInfo.fullDisplay) 已经是最新版本。")
                    }
                }
            }
        }.resume()
    }

    private static func pickAsset(from assets: [GitHubRelease.Asset]) -> GitHubRelease.Asset? {
        let targetSuffix = "-\(AppVersionInfo.arch).dmg"
        if let exact = assets.first(where: { $0.name.hasSuffix(targetSuffix) }) {
            return exact
        }
        return assets.first(where: { $0.name.hasSuffix(".dmg") })
    }

    private func presentUpdateWindow(release: GitHubRelease, asset: GitHubRelease.Asset?) {
        (NSApp.delegate as? AppDelegate)?.ensureDockVisible()
        updateWindow?.close()
        let win = UpdateDownloadWindow(release: release, asset: asset) { [weak self] dmgURL in
            self?.installAndRelaunch(dmgURL: dmgURL)
        }
        updateWindow = win
        win.showWindow(nil)
        win.window?.orderFrontRegardless()
        NSApp.activate(ignoringOtherApps: true)
    }

    /// 退出当前进程 → 后台挂载 DMG → 替换 /Applications/macsvn.app → 解除隔离并重新登记访达扩展 → 自动重启新版本。
    private func installAndRelaunch(dmgURL: URL) {
        let pid = ProcessInfo.processInfo.processIdentifier
        let scriptURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("macsvn-self-update-\(UUID().uuidString).sh")

        let script = """
        #!/bin/bash
        set -euo pipefail

        OLD_PID="\(pid)"
        DMG_PATH="\(dmgURL.path)"
        APP_DEST="/Applications/macsvn.app"
        EXT_ID="local.macsvn.FinderSync"
        MNT_DIR="$(mktemp -d /tmp/macsvn-update-mnt.XXXXXX)"

        cleanup() {
          hdiutil detach "$MNT_DIR" -quiet 2>/dev/null || hdiutil detach "$MNT_DIR" -force -quiet 2>/dev/null || true
          rm -rf "$MNT_DIR" "$DMG_PATH" "$0" 2>/dev/null || true
        }
        trap cleanup EXIT

        # 1) 等待旧进程退出
        for _ in $(seq 1 40); do
          if ! kill -0 "$OLD_PID" 2>/dev/null; then break; fi
          sleep 0.25
        done

        # 2) 挂载下载好的 DMG
        hdiutil attach "$DMG_PATH" -nobrowse -readonly -noverify -mountpoint "$MNT_DIR" >/dev/null
        SRC_APP="$MNT_DIR/macsvn.app"
        if [[ ! -d "$SRC_APP" ]]; then
          osascript -e 'display dialog "更新包中未找到 macsvn.app，安装已取消。" buttons {"好"} with icon stop' 2>/dev/null || true
          exit 1
        fi

        # 3) 覆盖安装到 /Applications 并解除隔离
        if [[ -w "/Applications" ]]; then
          rm -rf "$APP_DEST"
          ditto "$SRC_APP" "$APP_DEST"
          xattr -cr "$APP_DEST" 2>/dev/null || true
        else
          osascript -e "do shell script \\"rm -rf '$APP_DEST' && ditto '$SRC_APP' '$APP_DEST' && xattr -cr '$APP_DEST'\\" with administrator privileges"
        fi

        # 4) 重新登记宿主应用与访达扩展
        LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
        "$LSREGISTER" -f "$APP_DEST" 2>/dev/null || true
        pluginkit -r "$APP_DEST/Contents/PlugIns/FinderSync.appex" 2>/dev/null || true
        pluginkit -a "$APP_DEST/Contents/PlugIns/FinderSync.appex" 2>/dev/null || true
        pluginkit -e use -i "$EXT_ID" 2>/dev/null || true

        # 5) 卸载镜像并启动新版本
        hdiutil detach "$MNT_DIR" -quiet 2>/dev/null || true
        open -n "$APP_DEST"
        """

        do {
            try script.write(to: scriptURL, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptURL.path)
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/bin/bash")
            proc.arguments = [scriptURL.path]
            proc.standardOutput = FileHandle.nullDevice
            proc.standardError = FileHandle.nullDevice
            try proc.run()
            NSApp.terminate(nil)
        } catch {
            Dialog.info("安装更新失败", error.localizedDescription)
        }
    }
}

/// 发现新版本 / 下载进度 / 一键重启安装窗口。
private final class UpdateDownloadWindow: NSWindowController, URLSessionDownloadDelegate {
    private let release: GitHubRelease
    private let asset: GitHubRelease.Asset?
    private let onInstall: (URL) -> Void

    private let statusLabel = NSTextField(labelWithString: "")
    private let progressBar = NSProgressIndicator()
    private let primaryButton = NSButton(title: "下载更新", target: nil, action: nil)
    private let browserButton = NSButton(title: "在浏览器中查看", target: nil, action: nil)
    private let cancelButton = NSButton(title: "稍后提醒", target: nil, action: nil)

    private var session: URLSession?
    private var downloadTask: URLSessionDownloadTask?
    private var downloadedDMG: URL?

    init(release: GitHubRelease, asset: GitHubRelease.Asset?, onInstall: @escaping (URL) -> Void) {
        self.release = release
        self.asset = asset
        self.onInstall = onInstall

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 560, height: 420),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "发现新版本 \(release.tagName)"
        super.init(window: window)

        let titleLabel = NSTextField(labelWithString: "macsvn \(release.tagName) 已发布")
        titleLabel.font = NSFont.boldSystemFont(ofSize: 16)

        var sub = "当前版本：v\(AppVersionInfo.shortVersion)  →  最新版本：\(release.tagName)"
        if let asset {
            let sizeStr = ByteCountFormatter.string(fromByteCount: asset.size, countStyle: .file)
            sub += "（\(asset.name)，\(sizeStr)）"
        }
        let subLabel = NSTextField(labelWithString: sub)
        subLabel.font = NSFont.systemFont(ofSize: 12)
        subLabel.textColor = .secondaryLabelColor

        let notesView = NSTextView()
        notesView.isEditable = false
        notesView.isSelectable = true
        notesView.drawsBackground = true
        notesView.backgroundColor = .textBackgroundColor
        notesView.textContainerInset = NSSize(width: 12, height: 12)
        notesView.linkTextAttributes = [
            .foregroundColor: NSColor.linkColor,
            .underlineStyle: NSUnderlineStyle.single.rawValue,
            .cursor: NSCursor.pointingHand
        ]
        let rawNotes = (release.body?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
            ? release.body!
            : "暂无详细更新说明。"
        notesView.textStorage?.setAttributedString(MarkdownRenderer.render(rawNotes))
        let notesScroll = NSScrollView()
        notesScroll.documentView = notesView
        notesScroll.hasVerticalScroller = true
        notesScroll.borderType = .bezelBorder

        progressBar.isIndeterminate = false
        progressBar.minValue = 0
        progressBar.maxValue = 100
        progressBar.doubleValue = 0
        progressBar.isHidden = true

        statusLabel.font = NSFont.systemFont(ofSize: 11)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.stringValue = asset != nil
            ? "点击「下载更新」后可一键重启并覆盖安装到 /Applications。"
            : "未找到适配当前架构（\(AppVersionInfo.arch)）的 DMG 安装包，请前往浏览器手动下载。"

        primaryButton.target = self
        primaryButton.action = #selector(primaryTapped)
        primaryButton.bezelStyle = .rounded
        primaryButton.keyEquivalent = "\r"
        primaryButton.isEnabled = asset != nil

        browserButton.target = self
        browserButton.action = #selector(openInBrowser)

        cancelButton.target = self
        cancelButton.action = #selector(cancelTapped)

        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let footer = NSStackView(views: [browserButton, spacer, cancelButton, primaryButton])
        footer.orientation = .horizontal
        footer.spacing = 8

        let stack = NSStackView(views: [titleLabel, subLabel, notesScroll, progressBar, statusLabel, footer])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: 16, left: 16, bottom: 14, right: 16)
        stack.translatesAutoresizingMaskIntoConstraints = false
        window.contentView = stack
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: window.contentView!.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: window.contentView!.trailingAnchor),
            stack.topAnchor.constraint(equalTo: window.contentView!.topAnchor),
            stack.bottomAnchor.constraint(equalTo: window.contentView!.bottomAnchor),
            notesScroll.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -32),
            progressBar.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -32),
            footer.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -32)
        ])
        window.center()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    @objc private func primaryTapped() {
        if let dmg = downloadedDMG {
            primaryButton.isEnabled = false
            statusLabel.stringValue = "正在退出并安装更新，请稍候…"
            onInstall(dmg)
            return
        }
        guard let asset, let url = URL(string: asset.browserDownloadURL) else { return }
        primaryButton.isEnabled = false
        primaryButton.title = "下载中…"
        cancelButton.title = "取消下载"
        progressBar.isHidden = false
        progressBar.doubleValue = 0
        statusLabel.stringValue = "正在连接下载服务器…"

        let config = URLSessionConfiguration.default
        let sess = URLSession(configuration: config, delegate: self, delegateQueue: .main)
        session = sess
        let task = sess.downloadTask(with: url)
        downloadTask = task
        task.resume()
    }

    @objc private func openInBrowser() {
        if let url = URL(string: release.htmlURL) {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func cancelTapped() {
        downloadTask?.cancel()
        session?.invalidateAndCancel()
        close()
    }

    // MARK: - URLSessionDownloadDelegate

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        let total = totalBytesExpectedToWrite > 0 ? totalBytesExpectedToWrite : (asset?.size ?? 0)
        if total > 0 {
            let pct = min(100.0, Double(totalBytesWritten) * 100.0 / Double(total))
            progressBar.isIndeterminate = false
            progressBar.doubleValue = pct
            let gotStr = ByteCountFormatter.string(fromByteCount: totalBytesWritten, countStyle: .file)
            let totStr = ByteCountFormatter.string(fromByteCount: total, countStyle: .file)
            statusLabel.stringValue = String(format: "正在下载：%@ / %@ (%.0f%%)", gotStr, totStr, pct)
        } else {
            progressBar.isIndeterminate = true
            progressBar.startAnimation(nil)
            let gotStr = ByteCountFormatter.string(fromByteCount: totalBytesWritten, countStyle: .file)
            statusLabel.stringValue = "正在下载：\(gotStr)"
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        let dest = FileManager.default.temporaryDirectory
            .appendingPathComponent("macsvn-update-\(release.tagName)-\(UUID().uuidString).dmg")
        do {
            try? FileManager.default.removeItem(at: dest)
            try FileManager.default.moveItem(at: location, to: dest)
            downloadedDMG = dest
            progressBar.isIndeterminate = false
            progressBar.doubleValue = 100
            statusLabel.stringValue = "下载完成！点击「重启并安装」将自动替换新版本并重启 macsvn。"
            primaryButton.title = "重启并安装"
            primaryButton.isEnabled = true
            cancelButton.title = "稍后安装"
        } catch {
            statusLabel.stringValue = "保存安装包失败：\(error.localizedDescription)"
            primaryButton.title = "重试下载"
            primaryButton.isEnabled = true
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error else { return }
        let nsErr = error as NSError
        if nsErr.domain == NSURLErrorDomain && nsErr.code == NSURLErrorCancelled { return }
        statusLabel.stringValue = "下载失败：\(error.localizedDescription)"
        primaryButton.title = "重试下载"
        primaryButton.isEnabled = true
        cancelButton.title = "关闭"
    }
}

/// 轻量原生 Markdown → NSAttributedString 渲染器（适配深浅色模式、标题、列表、加粗、行内代码与可点击链接）。
private enum MarkdownRenderer {
    static func render(_ markdown: String) -> NSAttributedString {
        let out = NSMutableAttributedString()
        let lines = markdown
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")

        for (idx, rawLine) in lines.enumerated() {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            let isLast = idx == lines.count - 1
            let suffix = isLast ? "" : "\n"

            if trimmed.isEmpty {
                let p = NSMutableParagraphStyle()
                p.lineSpacing = 2
                out.append(NSAttributedString(string: suffix, attributes: [
                    .font: NSFont.systemFont(ofSize: 6),
                    .paragraphStyle: p
                ]))
                continue
            }

            if trimmed == "---" || trimmed == "***" || trimmed == "___" {
                let p = NSMutableParagraphStyle()
                p.paragraphSpacingBefore = 6
                p.paragraphSpacing = 6
                out.append(NSAttributedString(string: "────────────────────────────────────────\(suffix)", attributes: [
                    .font: NSFont.systemFont(ofSize: 10),
                    .foregroundColor: NSColor.separatorColor,
                    .paragraphStyle: p
                ]))
                continue
            }

            if trimmed.hasPrefix("### ") {
                out.append(heading(String(trimmed.dropFirst(4)), size: 13.5, spaceBefore: 8, suffix: suffix))
                continue
            }
            if trimmed.hasPrefix("## ") {
                out.append(heading(String(trimmed.dropFirst(3)), size: 15, spaceBefore: 10, suffix: suffix))
                continue
            }
            if trimmed.hasPrefix("# ") {
                out.append(heading(String(trimmed.dropFirst(2)), size: 17, spaceBefore: 10, suffix: suffix))
                continue
            }

            let leadingSpaces = rawLine.prefix { $0 == " " || $0 == "\t" }.count
            if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") {
                let body = String(trimmed.dropFirst(2))
                let nested = leadingSpaces >= 2
                let bullet = nested ? "◦  " : "•  "
                let p = NSMutableParagraphStyle()
                p.lineSpacing = 4
                p.paragraphSpacing = 3
                p.firstLineHeadIndent = nested ? 22 : 8
                p.headIndent = nested ? 34 : 20

                let lineAttr = NSMutableAttributedString(string: bullet, attributes: [
                    .font: NSFont.systemFont(ofSize: 12.5, weight: .medium),
                    .foregroundColor: NSColor.secondaryLabelColor,
                    .paragraphStyle: p
                ])
                lineAttr.append(renderInline(body, baseFont: NSFont.systemFont(ofSize: 12.5), paragraph: p))
                lineAttr.append(NSAttributedString(string: suffix, attributes: [.paragraphStyle: p]))
                out.append(lineAttr)
                continue
            }

            let p = NSMutableParagraphStyle()
            p.lineSpacing = 4
            p.paragraphSpacing = 4
            let para = renderInline(trimmed, baseFont: NSFont.systemFont(ofSize: 12.5), paragraph: p)
            let mutable = NSMutableAttributedString(attributedString: para)
            mutable.append(NSAttributedString(string: suffix, attributes: [.paragraphStyle: p]))
            out.append(mutable)
        }
        return out
    }

    private static func heading(_ text: String, size: CGFloat, spaceBefore: CGFloat, suffix: String) -> NSAttributedString {
        let p = NSMutableParagraphStyle()
        p.paragraphSpacingBefore = spaceBefore
        p.paragraphSpacing = 4
        let font = NSFont.boldSystemFont(ofSize: size)
        let attr = NSMutableAttributedString(attributedString: renderInline(text, baseFont: font, paragraph: p))
        attr.append(NSAttributedString(string: suffix, attributes: [.font: font, .paragraphStyle: p]))
        return attr
    }

    /// 渲染行内 **加粗**、`代码`、[文字](链接)。
    private static func renderInline(_ text: String, baseFont: NSFont, paragraph: NSParagraphStyle) -> NSAttributedString {
        let baseAttrs: [NSAttributedString.Key: Any] = [
            .font: baseFont,
            .foregroundColor: NSColor.labelColor,
            .paragraphStyle: paragraph
        ]
        let boldFont = NSFontManager.shared.convert(baseFont, toHaveTrait: .boldFontMask)
        let codeFont = NSFont.monospacedSystemFont(ofSize: max(11, baseFont.pointSize - 0.5), weight: .regular)

        let pattern = #"(\[([^\]]+)\]\(([^)]+)\)|\*\*([^*]+)\*\*|`([^`]+)`)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            return NSAttributedString(string: text, attributes: baseAttrs)
        }

        let nsText = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: nsText.length))
        if matches.isEmpty {
            return NSAttributedString(string: text, attributes: baseAttrs)
        }

        let result = NSMutableAttributedString()
        var cursor = 0
        for match in matches {
            let full = match.range
            if full.location > cursor {
                let plain = nsText.substring(with: NSRange(location: cursor, length: full.location - cursor))
                result.append(NSAttributedString(string: plain, attributes: baseAttrs))
            }

            if match.range(at: 2).location != NSNotFound, match.range(at: 3).location != NSNotFound {
                let label = nsText.substring(with: match.range(at: 2))
                let href = nsText.substring(with: match.range(at: 3))
                var attrs = baseAttrs
                attrs[.foregroundColor] = NSColor.linkColor
                if let url = URL(string: href) {
                    attrs[.link] = url
                }
                result.append(NSAttributedString(string: label, attributes: attrs))
            } else if match.range(at: 4).location != NSNotFound {
                let boldText = nsText.substring(with: match.range(at: 4))
                var attrs = baseAttrs
                attrs[.font] = boldFont
                result.append(NSAttributedString(string: boldText, attributes: attrs))
            } else if match.range(at: 5).location != NSNotFound {
                let codeText = nsText.substring(with: match.range(at: 5))
                var attrs = baseAttrs
                attrs[.font] = codeFont
                attrs[.backgroundColor] = NSColor.quaternaryLabelColor
                result.append(NSAttributedString(string: " \(codeText) ", attributes: attrs))
            }

            cursor = full.location + full.length
        }

        if cursor < nsText.length {
            let tail = nsText.substring(from: cursor)
            result.append(NSAttributedString(string: tail, attributes: baseAttrs))
        }
        return result
    }
}
