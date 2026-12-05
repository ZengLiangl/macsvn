import AppKit

struct EnvironmentStatus {
    let isInApplications: Bool
    let svnPath: String
    let svnAvailable: Bool
    let finderSyncRegistered: Bool
    let finderSyncEnabled: Bool
    let workingCopyCount: Int

    var isFullyReady: Bool {
        isInApplications && svnAvailable && finderSyncRegistered && finderSyncEnabled && workingCopyCount > 0
    }
}

enum ExtensionDiagnostics {
    static let applicationsAppPath = "/Applications/macsvn.app"
    static let extensionBundleID = "local.macsvn.FinderSync"

    static func check(database: AppDatabase) -> EnvironmentStatus {
        let bundlePath = URL(fileURLWithPath: Bundle.main.bundlePath).standardizedFileURL.path
        let isInApps = bundlePath == applicationsAppPath
        let svnPath = database.loadSettings().svnPath
        let svnOK = FileManager.default.isExecutableFile(atPath: svnPath)
        let (registered, enabled) = finderSyncState()
        let count = database.loadWorkingCopies().count
        return EnvironmentStatus(
            isInApplications: isInApps,
            svnPath: svnPath,
            svnAvailable: svnOK,
            finderSyncRegistered: registered,
            finderSyncEnabled: enabled,
            workingCopyCount: count
        )
    }

    static func finderSyncState() -> (registered: Bool, enabled: Bool) {
        let output = runTool("/usr/bin/pluginkit", args: ["-m", "-v", "-p", "com.apple.FinderSync"])
        let lines = output.split(whereSeparator: \.isNewline).map(String.init)
        guard let match = lines.first(where: { $0.contains(extensionBundleID) }) else {
            return (false, false)
        }
        let trimmed = match.trimmingCharacters(in: .whitespaces)
        let enabled = trimmed.hasPrefix("+")
        return (true, enabled)
    }

    static func finderSyncEnabled() -> Bool {
        finderSyncState().enabled
    }

    static func registerFinderSync(completion: @escaping (Bool) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let appPath = FileManager.default.fileExists(atPath: applicationsAppPath)
                ? applicationsAppPath
                : Bundle.main.bundlePath
            let appexPath = "\(appPath)/Contents/PlugIns/FinderSync.appex"
            let lsregister = "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"

            _ = runTool("/usr/bin/xattr", args: ["-cr", appPath])
            _ = runTool(lsregister, args: ["-f", appPath])
            _ = runTool("/usr/bin/pluginkit", args: ["-a", appexPath])
            _ = runTool("/usr/bin/pluginkit", args: ["-e", "use", "-i", extensionBundleID])

            let state = finderSyncState()
            DispatchQueue.main.async {
                completion(state.registered)
            }
        }
    }

    static func moveToApplicationsAndRelaunch() {
        let currentPath = URL(fileURLWithPath: Bundle.main.bundlePath).standardizedFileURL.path
        guard currentPath != applicationsAppPath else { return }

        let alert = NSAlert()
        alert.messageText = "移至「应用程序」文件夹？"
        alert.informativeText = "访达扩展需要宿主应用固定在 /Applications/macsvn.app，才能稳定登记和加载。确定后将自动复制并重新打开应用。"
        alert.addButton(withTitle: "移至应用程序并重启")
        alert.addButton(withTitle: "取消")
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        DispatchQueue.global(qos: .userInitiated).async {
            let fm = FileManager.default
            if fm.fileExists(atPath: applicationsAppPath) {
                try? fm.removeItem(atPath: applicationsAppPath)
            }
            let copyCode = runToolExitCode("/usr/bin/ditto", args: [currentPath, applicationsAppPath])
            guard copyCode == 0 else {
                DispatchQueue.main.async {
                    Dialog.info("复制失败", "无法写入 /Applications/macsvn.app，请检查权限或手动将 macsvn.app 拖入「应用程序」文件夹。")
                }
                return
            }
            _ = runTool("/usr/bin/xattr", args: ["-cr", applicationsAppPath])
            let lsregister = "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
            _ = runTool(lsregister, args: ["-f", applicationsAppPath])
            let appexPath = "\(applicationsAppPath)/Contents/PlugIns/FinderSync.appex"
            _ = runTool("/usr/bin/pluginkit", args: ["-a", appexPath])
            _ = runTool("/usr/bin/pluginkit", args: ["-e", "use", "-i", extensionBundleID])

            DispatchQueue.main.async {
                let config = NSWorkspace.OpenConfiguration()
                config.createsNewApplicationInstance = true
                NSWorkspace.shared.openApplication(
                    at: URL(fileURLWithPath: applicationsAppPath),
                    configuration: config
                ) { _, _ in
                    DispatchQueue.main.async {
                        NSApp.terminate(nil)
                    }
                }
            }
        }
    }

    static func restartFinder() {
        DispatchQueue.global(qos: .userInitiated).async {
            _ = runTool("/usr/bin/killall", args: ["Finder"])
        }
    }

    static func revealLogFile() {
        let logURL = SupportPaths.root.appendingPathComponent("macsvn.log")
        if FileManager.default.fileExists(atPath: logURL.path) {
            NSWorkspace.shared.activateFileViewerSelecting([logURL])
        } else {
            NSWorkspace.shared.open(SupportPaths.root)
        }
    }

    static func openExtensionSettings() {
        let urls = [
            "x-apple.systempreferences:com.apple.ExtensionsPreferences",
            "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension"
        ]
        for item in urls {
            if let url = URL(string: item), NSWorkspace.shared.open(url) {
                return
            }
        }
        Dialog.info("扩展设置", "请打开系统设置，在「隐私与安全性 → 扩展」或「登录项与扩展」里启用 macsvn。")
    }

    @discardableResult
    private static func runTool(_ path: String, args: [String]) -> String {
        guard FileManager.default.isExecutableFile(atPath: path) else { return "" }
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: path)
        proc.arguments = args
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = FileHandle.nullDevice
        do {
            try proc.run()
            proc.waitUntilExit()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            return String(data: data, encoding: .utf8) ?? ""
        } catch {
            return ""
        }
    }

    private static func runToolExitCode(_ path: String, args: [String]) -> Int32 {
        guard FileManager.default.isExecutableFile(atPath: path) else { return -1 }
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: path)
        proc.arguments = args
        proc.standardOutput = FileHandle.nullDevice
        proc.standardError = FileHandle.nullDevice
        do {
            try proc.run()
            proc.waitUntilExit()
            return proc.terminationStatus
        } catch {
            return -1
        }
    }
}
