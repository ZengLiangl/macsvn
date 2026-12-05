import Foundation

enum LaunchAtLogin {
    private static let label = "local.macsvn"

    private static var agentURL: URL {
        SupportPaths.home
            .appendingPathComponent("Library/LaunchAgents", isDirectory: true)
            .appendingPathComponent("\(label).plist")
    }

    static var isEnabled: Bool {
        FileManager.default.fileExists(atPath: agentURL.path)
    }

    @discardableResult
    static func setEnabled(_ enabled: Bool) -> Bool {
        if !enabled {
            try? FileManager.default.removeItem(at: agentURL)
            return true
        }
        let executable: String
        let appExe = "/Applications/macsvn.app/Contents/MacOS/macsvn"
        if FileManager.default.isExecutableFile(atPath: appExe) {
            executable = appExe
        } else if let current = Bundle.main.executablePath {
            executable = current
        } else {
            return false
        }

        let dir = agentURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let plist: [String: Any] = [
            "Label": label,
            "ProgramArguments": [executable, "--background"],
            "RunAtLoad": true,
            "KeepAlive": false,
            "ProcessType": "Interactive"
        ]
        guard let data = try? PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0) else {
            return false
        }
        do {
            try data.write(to: agentURL, options: .atomic)
            return true
        } catch {
            return false
        }
    }
}
